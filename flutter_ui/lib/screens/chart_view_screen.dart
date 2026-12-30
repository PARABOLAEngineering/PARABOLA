import '../services/suggestion_service.dart';
import '../widgets/suggestion_spot.dart';
import 'dart:io';
import '../widgets/transit_calendar_sheet.dart';
import '../widgets/chart/sky_visibility_line.dart';
import '../widgets/chart/twilight_card.dart';
import 'dart:math' as math;
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show HapticFeedback;
import '../utils/midpoints.dart';
import '../utils/winding_ticks.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/body_categories.dart';
import '../utils/civil_time.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/scheduler.dart';
import '../services/report_diagnostics.dart';
import '../accessibility/accessible_chart_briefing_sheet.dart';

import '../monetization/ad_banner.dart';
import '../monetization/ad_slot.dart';
import '../accessibility/astro_semantics.dart';
import '../data/zodiac_kb_catalog.dart';
import '../feature_gates.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../theme.dart';
import '../widgets/lot_card.dart';
import '../monetization/ad_bridge.dart' show AdEditionPolicy;
import '../ffi_bridge.dart';
import '../planetarium/actual_sky_band.dart';
import '../planetarium/actual_sky_frame.dart';
import 'time_scrubber_screen.dart';
import '../widgets/chart/computation_hub_sheet.dart';
import '../widgets/liquid_glass.dart';
import 'create_case_screen.dart';
import 'human_design_screen.dart';
import '../services/case_tab_session.dart';
import '../services/cast_session_service.dart';
import '../services/cast_stage.dart';
import '../services/feature_route_dispatcher.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../services/workspace_tab_manager.dart';
import '../timeline/chart_timeline_scrubber.dart';
import '../timeline/timeline_controller.dart';
import '../timeline/timeline_models.dart';
import '../winding_controller.dart';
import '../widgets/advanced_sidereal_options_dropdown.dart';
import '../widgets/astro_info_tooltip.dart';
import '../widgets/beta_notice.dart';
import '../widgets/body_tooltip.dart';
import '../services/keymap.dart';
import '../widgets/app_shortcuts.dart' show chartMenuHandlers;
import '../widgets/cast_remote_sheet.dart';
import '../widgets/chart_avatar.dart';
import '../widgets/chart_case_actions_sheet.dart';
import '../widgets/chart_zoom_resize_frame.dart';
import '../widgets/export_and_send_sheet.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/chart/fixed_star_contact_row.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/nakshatra_pictograms.dart';
import '../widgets/numerology_card.dart';
import '../widgets/qr_share_sheet.dart';
import '../widgets/varga_accordion_sheet.dart';
import '../widgets/vedic_square_chart.dart';
import 'chart_wheel_painter.dart';
import '../chart/glyph_style.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import 'dasha_view_screen.dart'
    show
        DashaTimelineArgs,
        dashaLevelName,
        dashaTimelineIsolateEntry,
        formatDashaDuration,
        formatDashaTimestamp;
import '../widgets/app_feedback.dart';
import '../services/collab_session.dart';
import '../widgets/session_pointers.dart';
import 'collab_session_sheet.dart';
import '../widgets/button_ink_well.dart';


part '../widgets/chart/chart_inspector_panel.dart';
part '../widgets/chart/chart_analysis_panel.dart';
part '../widgets/chart/chart_settings_sheet.dart';

/// Returns true only when [data] represents a timed natal person chart
/// (excluding Live Sky, Event, Transit, Horary, Year Profile, and Unknown-Time charts).
bool isPersonNatalChartData(
  Map<String, dynamic>? data, {
  required bool hasLocation,
  required bool hasHouses,
}) {
  if (data == null) return false;
  if (data['isLive'] == true ||
      data['isLiveSky'] == true ||
      data['liveSky'] == true) {
    return false;
  }
  final desig =
      ((data['subjectDesignation'] as String?) ?? '').trim().toLowerCase();
  if (desig == 'event') return false;
  final type = ((data['type'] as String?) ?? '').trim().toLowerCase();
  if (type == 'event' || type == 'mundane' || type == 'election') return false;
  final role = ((data['role'] as String?) ?? '').trim().toLowerCase();
  const nonPersonRoles = {'event', 'transit', 'horary', 'year_profile'};
  if (nonPersonRoles.contains(role)) return false;
  final timeType =
      ((data['timeType'] as String?) ?? 'EXACT').trim().toUpperCase();
  if (timeType == 'UNKNOWN') return false;
  final prec =
      ((data['datePrecision'] as String?) ?? 'exact_date').trim().toLowerCase();
  if (prec == 'year_only') return false;
  if (!hasLocation || !hasHouses) return false;
  return true;
}

class ChartViewScreen extends StatefulWidget {
  final Map<String, dynamic>? initialArgs;
  final bool embeddedInTabHost;
  final String? tabId;
  final VoidCallback? onAttachmentChanged;

  const ChartViewScreen({
    super.key,
    this.initialArgs,
    this.embeddedInTabHost = false,
    this.tabId,
    this.onAttachmentChanged,
  });

  @override
  State<ChartViewScreen> createState() => _ChartViewScreenState();
}

class _ChartViewScreenState extends State<ChartViewScreen>
    with TickerProviderStateMixin {
  WindingController? _winding;
  @visibleForTesting
  WindingController? get windingForTest => _winding;
  TimelineController? _timeline;
  bool _timelineCollapsed = false;
  bool _betaNoticeDismissed = false;
  bool _biwheelScrubMode = false;
  bool _isNatalTransitContext = false;
  bool _canToggleTransits = false;
  bool _showTransitsOverlay = false;
  Map<String, dynamic>? _vargaTransitReport;
  String? _vargaTransitKey;
  bool _vargaTransitLoading = false;
  double _rollingHalfYears = kDefaultRollingTransitHalfYears;
  double _lifeSpanYears = kDefaultLifeSpanYears;
  double? _lastAppliedTimelineJd;
  bool _timelineBootstrapped = false;

  Map<String, dynamic>? _caseData;
  Map<String, dynamic>? _catalog;
  Map<String, dynamic>? _siderealCatalog;
  Map<String, dynamic>? _biwheelOuterChartArgs;
  List<Map<String, dynamic>> _comparisonOuterPlanets = const [];
  List<Map<String, dynamic>> _comparisonCrossAspects = const [];
  final List<_PinnedOuterTransitRing> _pinnedTransitRings = [];
  int _pinnedRingSeq = 0;
  bool _applyingSyncedEpoch = false;
  int? _lastSeenEpochSeq;
  StageChart? _followedChart;

  late AnimationController _tickController;
  late Animation<double> _tickAnim;
  late AnimationController _dragVisualController;

  final GlobalKey _wheelKey = GlobalKey();
  int? _draggingPlanetIndex;
  double _desktopChartRatio = 0.45;
  double? _frozenWheelAnchorLon;
  double _settleStartAnchorLon = 0.0;
  bool _isSettlingRelease = false;
  double? _prevPointerLon;
  double _unwrappedDragDeltaDeg = 0.0;
  final DegreeTickTracker _degreeTicks = DegreeTickTracker();

  int? _selectedPlanetIndex;
  int _activeTab = 0; // 0=Planets, 1=Houses, 2=Lots, 3=Aspects, 4=Midpoints, 5=Stars, 6=Dashas
  bool _showAspects = true;
  Set<String> _hiddenAspectBodies = const {};
  bool _showLots = true;

  String? _chartStyleOverride;
  String? _vedicLabelStyleOverride;
  bool? _showNakshatrasOverride;
  String? _mansionsOverride;
  bool _preferUserDefaults = false;
  ChartWheelRingHit? _hoveredWheelHit;
  Map<String, dynamic>? _liveDashaTimeline;
  bool _loadingChartDasha = false;
  bool _dashaSubscribed = false;
  final Set<String> _expandedChartDashaPaths = {};
  double? _lastDashaRefJd;
  int? _lastDashaAyanamsa;
  Map<String, dynamic>? _masterOfNativityReport;
  String? _masterOfNativityCacheKey;

  bool _arabicPartsEnabled = false;
  bool _showArabicPartsOnWheel = false;
  String _arabicPartsQuery = '';
  String _arabicPartsCategory = 'All';
  bool _arabicPartsTraditionalOnly = false;
  Set<String> _pinnedArabicPartIds = {};
  List<Map<String, dynamic>> _arabicParts = const [];
  List<Map<String, dynamic>> _pinnedArabicPartOverlays = const [];
  int _arabicPartsTotalCatalog = 0;
  bool _arabicPartsEffectiveDay = true;

  bool _showFixedStarsOnWheel = true;
  String _fixedStarCatalog = 'royal_behenian';
  double _fixedStarOrbDeg = 1.5;
  bool _fixedStarConjunctionsOnly = true;
  String _fixedStarsQuery = '';
  Set<String> _pinnedFixedStarIds = {};
  List<Map<String, dynamic>> _fixedStars = const [];
  int _fixedStarsTotalCatalog = 0;

  bool _showAsteroidsOnWheel = false;
  bool _showMidpointsOnWheel = false;
  String _asteroidTier = 'goddess_4';
  double _asteroidOrbDeg = 1.5;
  bool _asteroidConjunctionsOnly = true;
  String _asteroidsQuery = '';
  Set<int> _pinnedAsteroidIds = {};
  List<Map<String, dynamic>> _asteroids = const [];
  int _asteroidsTotalCatalog = 300;
  List<Map<String, dynamic>> _asteroidCatalogHits = const [];

  static const List<_StepOption> _stepOptions = [
    _StepOption('1H', 1 / 24),
    _StepOption('1D', 1),
    _StepOption('1W', 7),
    _StepOption('1M', 30.4368),
    _StepOption('1Y', 365.25),
  ];
  int _selectedStep = 1;

  @override
  void initState() {
    super.initState();
    if (isCastStage) CastStageHost.chart.addListener(_followPhoneChart);
    CollabSession.instance.addListener(_onSessionChanged);
    _tickController = AnimationController(
      vsync: this,
      duration: AppMotion.base,
    );
    _tickAnim =
        CurvedAnimation(parent: _tickController, curve: Curves.easeOutBack);
    _dragVisualController = AnimationController(
      vsync: this,
      duration: AppMotion.fast,
      reverseDuration: AppMotion.enter,
    );
    _dragVisualController.addStatusListener((status) {
      if (status == AnimationStatus.dismissed &&
          _isSettlingRelease &&
          mounted) {
        setState(() {
          _isSettlingRelease = false;
        });
      }
    });
    WorkspaceTabManager.instance.epochBus.addListener(_onWorkspaceEpochSignal);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Wheel pulse and drag-settle obey the platform reduce-motion setting.
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _tickController.duration = AppMotion.respect(reduceMotion, AppMotion.base);
    _dragVisualController.duration =
        AppMotion.respect(reduceMotion, AppMotion.fast);
    _dragVisualController.reverseDuration =
        AppMotion.respect(reduceMotion, AppMotion.enter);
    if (_caseData == null) {
      final routeArgs =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final srcArgs = widget.initialArgs ?? routeArgs;
      final defaultLoc = UserLocationService.instance.currentLocation;
      _caseData = srcArgs != null
          ? Map<String, dynamic>.from(srcArgs)
          : <String, dynamic>{
              'label': 'CHART',
              'location': defaultLoc.locationName,
              'chartData': {
                'jdUt': nowUtcJd(),
                'lat': defaultLoc.lat,
                'lon': defaultLoc.lon,
              },
            };
      // For bug reports: which fields are filled in, never their values.
      ReportDiagnostics.instance.noteChartRecord(_caseData);
      _loadCatalog();
      _initWinding();
      final outerRaw = _caseData?['biwheelOuterChart'];
      if (outerRaw is Map) {
        _biwheelOuterChartArgs =
            Map<String, dynamic>.from(outerRaw.cast<String, dynamic>());
        _loadComparisonBiwheel();
      }
    }
  }

  String? get _currentCaseId {
    final v = (_caseData?['caseId'] as String?)?.trim();
    return (v != null && v.isNotEmpty) ? v : null;
  }

  String? get _currentChartId {
    final v = (_caseData?['chartId'] as String?)?.trim();
    return (v != null && v.isNotEmpty) ? v : null;
  }

  String? _savedChartKey;
  Map<String, dynamic>? _savedChart;

  /// The saved chart record (for its photo), loaded once per case/chart pair.
  Map<String, dynamic>? get _savedChartRecord {
    final cid = _currentCaseId, chid = _currentChartId;
    final key = '$cid/$chid';
    if (key != _savedChartKey) {
      _savedChartKey = key;
      _savedChart = cid == null || chid == null || !ParabolaBridge.isAvailable
          ? null
          : asMapList(ParabolaBridge().getCase(cid)?['charts'])
              .where((c) => c['id'] == chid)
              .firstOrNull;
    }
    return _savedChart;
  }

  Future<void> _openChartPhotoActions() async {
    final cid = _currentCaseId, chid = _currentChartId;
    if (cid == null || chid == null) return;
    final chart = _savedChartRecord ??
        {'id': chid, 'label': resolveChartTitle(_caseData, fallback: 'Chart')};
    await showChartPhotoActions(context, caseId: cid, chart: chart, onChanged: (up) {
      if (!mounted) return;
      setState(() {
        _savedChart = asMapList(up['charts']).where((c) => c['id'] == chid).firstOrNull;
      });
    });
  }

  Widget _headerAvatar({required bool excludeSemantics}) => ChartAvatar(
        key: const Key('chart_view_avatar'),
        caseId: _currentCaseId,
        chart: _savedChartRecord,
        size: 28,
        excludeSemantics: excludeSemantics,
        fallback: const SizedBox.shrink(),
      );

  String? get _currentCaseTitle {
    final v = (_caseData?['caseTitle'] as String?)?.trim();
    return (v != null && v.isNotEmpty) ? v : null;
  }

  bool get _isSavedInCase =>
      _currentCaseId != null &&
      (_currentChartId != null || _caseData?['isSaved'] == true);

  Map<String, dynamic> _effectiveChartArgsForAction(WindingController w) {
    final merged = Map<String, dynamic>.from(_caseData ?? const {});
    final cd = Map<String, dynamic>.from(
      (merged['chartData'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
    cd['jdUt'] = w.currentJd;
    if (w.hasLocation) {
      cd['lat'] = w.lat;
      cd['lon'] = w.lon;
    }
    cd['hsys'] = w.hsys;
    if (w.siderealAyanamsa != null) {
      cd['siderealAyanamsa'] = w.siderealAyanamsa;
    }
    if (w.siderealConfig != null) {
      cd['siderealConfig'] = w.siderealConfig;
    }
    cd['vargaDivision'] = w.vargaDivision;
    if (w.vargaConventions.isNotEmpty) {
      cd['vargaConventions'] = w.vargaConventions;
    }
    merged['chartData'] = cd;
    merged['hasLocation'] = w.hasLocation;
    merged['hsys'] = w.hsys;
    merged['vargaDivision'] = w.vargaDivision;
    if (w.vargaConventions.isNotEmpty) {
      merged['vargaConventions'] = w.vargaConventions;
    }
    return merged;
  }

  Future<void> _openSaveOrAttachSheet(WindingController w) async {
    await showSaveOrAttachChartSheet(
      context,
      chartArgs: _effectiveChartArgsForAction(w),
      currentCaseId: _currentCaseId,
      currentCaseTitle: _currentCaseTitle,
      currentChartId: _currentChartId,
      tabId: widget.tabId,
      onAttachmentUpdated: ({
        String? caseId,
        String? caseTitle,
        String? chartId,
        String? label,
        required bool isSaved,
      }) {
        if (!mounted) return;
        final next = Map<String, dynamic>.from(_caseData ?? const {});
        if (caseId != null && caseId.isNotEmpty) {
          next['caseId'] = caseId;
        } else {
          next.remove('caseId');
        }
        if (caseTitle != null && caseTitle.isNotEmpty) {
          next['caseTitle'] = caseTitle;
        } else if (caseId == null) {
          next.remove('caseTitle');
        }
        if (chartId != null && chartId.isNotEmpty) {
          next['chartId'] = chartId;
        } else {
          next.remove('chartId');
        }
        if (label != null && label.isNotEmpty) {
          next['label'] = label;
        }
        next['isSaved'] = isSaved;
        _caseData = next;
      },
      onChanged: () {
        if (!mounted) return;
        widget.onAttachmentChanged?.call();
        setState(() {});
      },
    );
  }

  Future<void> _revertToStartingEpoch(WindingController w) async {
    _draggingPlanetIndex = null;
    _isSettlingRelease = false;
    _frozenWheelAnchorLon = null;
    _prevPointerLon = null;
    _unwrappedDragDeltaDeg = 0.0;
    if (_dragVisualController.status != AnimationStatus.dismissed) {
      _dragVisualController.reverse();
    }
    w.isDragging = false;
    w.dragPlanetIndex = null;
    await w.jumpToJd(w.natalJd);
    _lastAppliedTimelineJd = w.natalJd;
    if (mounted) {
      setState(() {});
    }
  }

  Map<String, dynamic> _buildEditArgsForCurrentChart(WindingController w) {
    final caseId = _currentCaseId;
    final chartId = _currentChartId;
    if (caseId != null && chartId != null && ParabolaBridge.isAvailable) {
      try {
        final detail = ParabolaBridge().getCase(caseId);
        final charts = (detail?['charts'] as List?) ?? const [];
        for (final item in charts) {
          if (item is Map && item['id'] == chartId) {
            return buildEditChartRouteArgs(
              caseId: caseId,
              caseTitle: (detail?['title'] as String?) ?? _currentCaseTitle,
              chartRecord: item.cast<String, dynamic>(),
            );
          }
        }
      } catch (_) {}
    }

    final data = _caseData ?? const <String, dynamic>{};
    final sq = (data['sparseQuery'] as Map?)?.cast<String, dynamic>();
    final dt = jdToUtcDateTime(w.natalJd);
    final synth = <String, dynamic>{
      'id': ?chartId,
      'label': resolveChartTitle(data, fallback: 'Natal Chart'),
      'role': (data['role'] as String?) ??
          (const {'event', 'election'}.contains(data['type']) ? 'event' : 'natal'),
      if (data['subjectDesignation'] != null)
        'subjectDesignation': data['subjectDesignation'],
      if (data['alertsOptIn'] != null) 'alertsOptIn': data['alertsOptIn'],
      if (data['contactInfo'] is Map) 'contactInfo': data['contactInfo'],
      if (data['pronouns'] != null) 'pronouns': data['pronouns'],
      'datePrecision': (data['datePrecision'] as String?) ?? 'exact_date',
      'timeType': (data['timeType'] as String?) ?? 'EXACT',
      'year': (data['year'] as num?)?.toInt() ??
          (sq?['year'] as num?)?.toInt() ??
          dt.year,
      'month': (data['month'] as num?)?.toInt() ??
          (sq?['month'] as num?)?.toInt() ??
          dt.month,
      'day': (data['day'] as num?)?.toInt() ??
          (sq?['day'] as num?)?.toInt() ??
          dt.day,
      'timeStr': (sq?['timeStr'] as String?) ??
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
      if (w.hasLocation && data['location'] != null) 'location': data['location'],
      if (w.hasLocation) 'lat': w.lat,
      if (w.hasLocation) 'lon': w.lon,
      if ((data['chartData'] as Map?)?['timezone'] != null)
        'timezone': (data['chartData'] as Map)['timezone'],
      'hsys': w.hsys,
      if (w.siderealAyanamsa != null) 'siderealAyanamsa': w.siderealAyanamsa,
      if (w.siderealConfig != null) 'siderealConfig': w.siderealConfig,
      if (data['zodiacMode'] != null) 'zodiacMode': data['zodiacMode'],
      if (data['receivedSettings'] is Map)
        'receivedSettings': data['receivedSettings'],
      if (data['preferUserDefaults'] != null)
        'preferUserDefaults': data['preferUserDefaults'],
      if (data['settingsSourceLabel'] != null)
        'settingsSourceLabel': data['settingsSourceLabel'],
      if (data['sourceFormat'] != null) 'sourceFormat': data['sourceFormat'],
    };
    if (caseId != null && chartId != null) {
      return buildEditChartRouteArgs(
        caseId: caseId,
        caseTitle: _currentCaseTitle,
        chartRecord: synth,
      );
    }
    final adHoc = buildEditChartRouteArgs(
      caseId: '',
      chartRecord: synth,
    );
    adHoc.remove('caseId');
    adHoc.remove('chartId');
    adHoc['editAdHoc'] = true;
    return adHoc;
  }

  /// Saves an unsaved chart (opened without a case) as a new case.
  void _saveAsCase() {
    final input = Map<String, dynamic>.from(_caseData!['saveAsCaseInput'] as Map);
    Map<String, dynamic>? created;
    try {
      created = ParabolaBridge.isAvailable
          ? ParabolaBridge().createCase(
              title: (input['label'] as String?) ?? _l.chartMenuSaveAsCase,
              category: (_caseData!['saveAsCaseCategory'] as String?) ?? 'person',
              initialChart: input,
            )
          : null;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return;
    }
    if (created == null || !mounted) return;
    Navigator.pushReplacementNamed(context, '/case_workspace',
        arguments: {'caseId': created['id'], 'initialCaseData': created});
  }

  Future<void> _editCurrentChart(WindingController w) async {
    final res = await Navigator.pushNamed(
      context,
      '/create_case',
      arguments: _buildEditArgsForCurrentChart(w),
    );
    if (!mounted || res == null) return;

    Map<String, dynamic>? updatedCaseData;
    if (res is Map && res['editAdHocResult'] == true) {
      final r = res.cast<String, dynamic>();
      final next = Map<String, dynamic>.from(_caseData ?? const {});
      next['label'] = r['label'];
      next['date'] = r['date'];
      next['location'] = r['location'];
      next['hasLocation'] = r['hasLocation'];
      next['datePrecision'] = r['datePrecision'];
      next['year'] = r['year'];
      if (r['month'] != null) {
        next['month'] = r['month'];
      } else {
        next.remove('month');
      }
      if (r['day'] != null) {
        next['day'] = r['day'];
      } else {
        next.remove('day');
      }
      next['type'] = r['type'];
      next['role'] = r['role'];
      next['subjectDesignation'] = r['subjectDesignation'];
      next['alertsOptIn'] = r['alertsOptIn'];
      if (r['contactInfo'] != null) next['contactInfo'] = r['contactInfo'];
      next['pronouns'] = r['pronouns'];
      next['timeType'] = r['timeType'];
      next['hsys'] = r['hsys'];
      next['sparseQuery'] = r['sparseQuery'];
      if (r['siderealAyanamsa'] != null) {
        next['siderealAyanamsa'] = r['siderealAyanamsa'];
      } else {
        next.remove('siderealAyanamsa');
      }
      next['zodiacMode'] = r['zodiacMode'];
      if (r['siderealConfig'] != null) {
        next['siderealConfig'] = r['siderealConfig'];
      } else {
        next.remove('siderealConfig');
      }
      next['chartData'] = {
        'jdUt': r['jdUt'],
        'lat': r['lat'],
        'lon': r['lon'],
        'timezone': r['timezone'],
        'hasHouses': r['hasHouses'],
        'hsys': r['hsys'],
      };
      updatedCaseData = next;
    } else if (_currentCaseId != null && _currentChartId != null) {
      Map<String, dynamic>? caseDetail =
          res is Map ? res.cast<String, dynamic>() : null;
      if (caseDetail == null && ParabolaBridge.isAvailable) {
        try {
          caseDetail = ParabolaBridge().getCase(_currentCaseId!);
        } catch (_) {}
      }
      final charts = (caseDetail?['charts'] as List?) ?? const [];
      Map<String, dynamic>? editedRec;
      for (final item in charts) {
        if (item is Map && item['id'] == _currentChartId) {
          editedRec = item.cast<String, dynamic>();
          break;
        }
      }
      if (editedRec != null) {
        final next = Map<String, dynamic>.from(_caseData ?? const {});
        final hasLoc = editedRec['locationKnown'] == true &&
            editedRec['lat'] != null &&
            editedRec['lon'] != null;
        next['label'] = editedRec['label'] ?? next['label'];
        next['role'] = editedRec['role'];
        next['type'] = (editedRec['role'] == 'event') ? 'event' : 'natal';
        next['subjectDesignation'] = editedRec['subjectDesignation'];
        next['alertsOptIn'] = editedRec['alertsOptIn'];
        next['contactInfo'] = editedRec['contactInfo'];
        next['pronouns'] = editedRec['pronouns'];
        next['datePrecision'] = editedRec['datePrecision'];
        next['timeType'] = editedRec['timeType'];
        next['year'] = editedRec['year'];
        next['month'] = editedRec['month'];
        next['day'] = editedRec['day'];
        next['location'] = editedRec['locationName'] ?? next['location'];
        next['hasLocation'] = hasLoc;
        next['locationKnown'] = editedRec['locationKnown'];
        next['hsys'] = editedRec['hsys'];
        if (editedRec['siderealAyanamsa'] != null) {
          next['siderealAyanamsa'] = editedRec['siderealAyanamsa'];
        } else {
          next.remove('siderealAyanamsa');
        }
        next['zodiacMode'] = editedRec['zodiacMode'];
        if (editedRec['siderealConfig'] != null) {
          next['siderealConfig'] = editedRec['siderealConfig'];
        } else {
          next.remove('siderealConfig');
        }
        if (editedRec['receivedSettings'] != null) {
          next['receivedSettings'] = editedRec['receivedSettings'];
        }
        if (editedRec['preferUserDefaults'] != null) {
          next['preferUserDefaults'] = editedRec['preferUserDefaults'];
        }
        next.remove('sparseQuery');
        next.remove('initialDashaTimeline');
        next['chartData'] = {
          'jdUt': editedRec['jdUt'],
          'lat': editedRec['lat'] ?? 0.0,
          'lon': editedRec['lon'] ?? 0.0,
          'timezone': editedRec['timezone'] ?? 'UTC',
          'hsys': editedRec['hsys'],
          'hasHouses': hasLoc &&
              editedRec['datePrecision'] == 'exact_date' &&
              ((editedRec['timeType'] as String?) ?? 'EXACT') != 'UNKNOWN',
        };
        updatedCaseData = next;
      }
    }

    if (updatedCaseData == null) return;
    _caseData = updatedCaseData;
    _timeline?.removeListener(_onTimelineChanged);
    _timeline?.dispose();
    _timeline = null;
    _winding?.removeListener(_onWindingChanged);
    _winding?.dispose();
    _winding = null;
    _masterOfNativityReport = null;
    _masterOfNativityCacheKey = null;
    _liveDashaTimeline = null;
    _selectedPlanetIndex = null;
    _initWinding();
    if (mounted) {
      setState(() {});
    }
  }

  bool _shouldShowMasterOfNativity(WindingController w) {
    if (!AppThemeController.instance.isTraditionalLensActive) return false;
    return isPersonNatalChartData(
      _caseData,
      hasLocation: w.hasLocation,
      hasHouses: w.hasHouses,
    );
  }

  void _ensureMasterOfNativityLoaded(WindingController w) {
    if (!_shouldShowMasterOfNativity(w)) return;
    final lens = AppThemeController.instance.preferredMasterOfNativityLens;
    final allowModern = AppThemeController
        .instance.defaultChartSettings.allowModernMasterOfNativity;
    final key =
        '${w.natalJd.toStringAsFixed(6)}|${w.lat.toStringAsFixed(4)}|${w.lon.toStringAsFixed(4)}|${w.hsys}|${w.zodiacMode}|${w.siderealAyanamsa}|$lens|$allowModern';
    if (_masterOfNativityCacheKey == key) return;
    _masterOfNativityCacheKey = key;
    final res = ParabolaBridge().getMasterOfNativitySync(
      jdUt: w.natalJd,
      lat: w.lat,
      lon: w.lon,
      hsys: w.hsys,
      lens: lens,
      allowModernPlanets: allowModern,
    );
    final rpt = (res['report'] as Map?)?.cast<String, dynamic>();
    if (rpt != null) {
      _masterOfNativityReport = rpt;
    }
  }

  String? _masterOfNativityPlanetName(WindingController w) {
    if (!_shouldShowMasterOfNativity(w)) return null;
    final rpt = _masterOfNativityReport;
    if (rpt == null) return null;
    final lens = (rpt['lens'] as String?) ??
        AppThemeController.instance.preferredMasterOfNativityLens;
    final raw = (rpt['masterPlanet'] as String?) ??
        (lens == 'hellenistic'
            ? ((rpt['oikodespotesWinner'] as String?) ??
                (rpt['oikodespotesDomicile'] as String?) ??
                (rpt['oikodespotesBound'] as String?))
            : (rpt['almutenWinner'] as String?));
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed.toLowerCase() == 'sun') {
      return null;
    }
    return trimmed;
  }

  Future<void> _deriveChartFromMoment(
    WindingController w, {
    required double jdUt,
    required String label,
    required String sourceFormat,
  }) async {
    await CaseTabSessionManager.instance.deriveChartAndOpenTab(
      context: context,
      caseId: _currentCaseId,
      caseTitle: _currentCaseTitle,
      sourceChartId: _currentChartId,
      label: label,
      jdUt: jdUt,
      lat: w.lat,
      lon: w.lon,
      hasLocation: w.hasLocation,
      locationName: _caseData?['location'] as String?,
      hsys: w.hsys,
      siderealAyanamsa: w.siderealAyanamsa,
      siderealConfig: w.siderealConfig,
      role: 'derived',
      sourceFormat: sourceFormat,
    );
  }

  void _loadCatalog() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      _catalog = ParabolaBridge().getSystemCatalog();
      _siderealCatalog = ParabolaBridge().getSiderealCatalog();
    } catch (_) {}
  }

  Map<String, dynamic>? _buildSparseQueryFromCaseData(Map<String, dynamic> data) {
    final explicit = data['sparseQuery'];
    if (explicit is Map) {
      return explicit.cast<String, dynamic>();
    }
    final prec = data['datePrecision'] as String?;
    final hasLoc = (data['hasLocation'] as bool?) ??
        (data['locationKnown'] as bool?) ??
        true;
    final tType =
        ((data['timeType'] as String?) ?? (data['time_type'] as String?) ?? 'EXACT')
            .toUpperCase();
    final isSparse = !hasLoc ||
        (prec != null && prec != 'exact_date') ||
        tType == 'UNKNOWN';
    if (!isSparse) return null;

    final chartData = data['chartData'] as Map<String, dynamic>? ?? {};
    final jd = (chartData['jdUt'] as num?)?.toDouble() ??
        (chartData['jd_ut'] as num?)?.toDouble() ??
        (data['jdUt'] as num?)?.toDouble() ??
        (data['jd_ut'] as num?)?.toDouble() ??
        2451545.0;
    final dt = jdToUtcDateTime(jd);
    return {
      'year': (data['year'] as num?)?.toInt() ?? dt.year,
      if (prec == 'year_month' || prec == 'exact_date' || prec == null)
        'month': (data['month'] as num?)?.toInt() ?? dt.month,
      if (prec == 'exact_date' || prec == null)
        'day': (data['day'] as num?)?.toInt() ?? dt.day,
      'timeType': tType,
      if (tType == 'EXACT' && data['time'] is String)
        'timeStr': data['time'],
      if (hasLoc && data['location'] is String)
        'locationName': data['location'],
      if (hasLoc && chartData['lat'] != null)
        'lat': (chartData['lat'] as num).toDouble(),
      if (hasLoc && chartData['lon'] != null)
        'lon': (chartData['lon'] as num).toDouble(),
      if (hasLoc && chartData['timezone'] is String)
        'timezone': chartData['timezone'],
      'hsys': (data['hsys'] as String?) ?? 'W',
      if (data['siderealAyanamsa'] != null)
        'siderealAyanamsa': (data['siderealAyanamsa'] as num).toInt(),
      if (data['siderealConfig'] is Map)
        'siderealConfig': (data['siderealConfig'] as Map).cast<String, dynamic>(),
      'bodyIds': List<int>.from(kPlanetIds),
    };
  }

  void _initWinding() {
    final data = _caseData!;
    final chartData = data['chartData'] as Map<String, dynamic>? ?? {};
    final jd = (chartData['jdUt'] as num?)?.toDouble() ??
        (chartData['jd_ut'] as num?)?.toDouble() ??
        (data['jdUt'] as num?)?.toDouble() ??
        (data['jd_ut'] as num?)?.toDouble() ??
        2451545.0;
    final lat = (chartData['lat'] as num?)?.toDouble() ??
        (data['lat'] as num?)?.toDouble() ??
        0.0;
    final lon = (chartData['lon'] as num?)?.toDouble() ??
        (data['lon'] as num?)?.toDouble() ??
        0.0;
    final hasLoc = (data['hasLocation'] as bool?) ??
        (data['locationKnown'] as bool?) ??
        true;
    final sparseQuery = _buildSparseQueryFromCaseData(data);
    final rawSidCfg = data['siderealConfig'] ??
        sparseQuery?['siderealConfig'] ??
        chartData['siderealConfig'];

    _preferUserDefaults = (data['preferUserDefaults'] as bool?) ?? false;
    final defs = _effectiveBaseSettings;
    _showAspects = defs.showAspectsDefault;
    _showLots = defs.showLotsDefault;
    _arabicPartsEnabled = defs.showArabicPartsDefault;
    _pinnedArabicPartIds = Set<String>.from(defs.pinnedArabicPartIds);
    _showArabicPartsOnWheel =
        defs.showArabicPartsDefault && defs.pinnedArabicPartIds.isNotEmpty;
    _showFixedStarsOnWheel = defs.showFixedStarsDefault;
    _fixedStarCatalog = defs.fixedStarCatalog;
    _fixedStarOrbDeg = defs.fixedStarOrbDeg;
    _fixedStarConjunctionsOnly = defs.fixedStarConjunctionsOnly;
    _pinnedFixedStarIds = Set<String>.from(defs.pinnedFixedStarIds);
    _showAsteroidsOnWheel = defs.showAsteroidsOverlayDefault;
    _asteroidTier = defs.asteroidCatalogTier;
    _asteroidOrbDeg = defs.asteroidOrbDeg;
    _asteroidConjunctionsOnly = defs.asteroidConjunctionsOnly;
    _pinnedAsteroidIds = Set<int>.from(defs.pinnedAsteroidIds);
    final rawVargaDiv = (_hasReceivedSettings && _preferUserDefaults)
        ? defs.vargaDivision
        : ((data['vargaDivision'] as String?) ??
            (chartData['vargaDivision'] as String?) ??
            defs.vargaDivision);
    final rawVargaConv = (_hasReceivedSettings && _preferUserDefaults)
        ? defs.vargaConventions.toWire()
        : ((data['vargaConventions'] as Map?)?.cast<String, dynamic>() ??
            (chartData['vargaConventions'] as Map?)?.cast<String, dynamic>() ??
            defs.vargaConventions.toWire());
    final rawHsys = (_hasReceivedSettings && _preferUserDefaults)
        ? defs.houseSystem
        : ((data['hsys'] as String?) ??
            (chartData['hsys'] as String?) ??
            defs.houseSystem);
    final rawAyanamsa = (_hasReceivedSettings && _preferUserDefaults)
        ? defs.effectiveSiderealAyanamsa
        : ((data['siderealAyanamsa'] as num?)?.toInt() ??
            (sparseQuery?['siderealAyanamsa'] as num?)?.toInt() ??
            defs.effectiveSiderealAyanamsa);
    final effectiveSidCfg =
        (_hasReceivedSettings && _preferUserDefaults && defs.zodiacMode != 'sidereal')
            ? null
            : (rawSidCfg is Map ? rawSidCfg.cast<String, dynamic>() : null);

    _winding = WindingController(
      currentJd: jd,
      lat: lat,
      lon: lon,
      hsys: rawHsys,
      siderealAyanamsa: rawAyanamsa,
      siderealConfig: effectiveSidCfg,
      bodyIds: defs.effectiveBodyIds(),
      chartOptions: defs.toWire(),
      hasLocation: hasLoc,
      sparseQuery: sparseQuery,
      initialVargaDivision: rawVargaDiv,
      initialVargaConventions: rawVargaConv,
    );
    _winding!.addListener(_onWindingChanged);
    _winding!.loadInitialChart();
    _winding!.ensureVargaSuiteCached();
    if (_showAsteroidsOnWheel || _activeTab == 7) {
      Future.microtask(() {
        if (mounted) _refreshAsteroids(notify: true);
      });
    }
    _initChartTimeline();
    _syncCastStage();
    _syncChartDashaSubscription();
    if (_caseData?['initialDashaTimeline'] is Map) {
      _liveDashaTimeline =
          (_caseData!['initialDashaTimeline'] as Map).cast<String, dynamic>();
    } else if (_shouldShowBakedDashas(_winding!)) {
      Future.microtask(() {
        if (mounted && _winding != null) {
          _refreshChartDasha(_winding!);
        }
      });
    }
  }

  bool get _hasReceivedSettings => _caseData?['receivedSettings'] is Map;

  String get _settingsSourceLabel {
    final raw = (_caseData?['settingsSourceLabel'] as String?)?.trim() ?? '';
    return raw.isNotEmpty ? raw : _l.chartSettingsReceivedDefaults;
  }

  DefaultChartSettingsConfig get _effectiveBaseSettings {
    final userDefs = AppThemeController.instance.defaultChartSettings;
    if (_hasReceivedSettings && !_preferUserDefaults) {
      final raw = _caseData!['receivedSettings'] as Map;
      return DefaultChartSettingsConfig.fromWire(raw.cast<String, dynamic>());
    }
    if (_hasReceivedSettings) return userDefs;
    // A zodiac chosen for this chart outlives a change of the default.
    final own = _caseData?['zodiacMode'] as String?;
    if (own != null) return userDefs.copyWith(zodiacMode: own);
    final aya = (_caseData?['siderealAyanamsa'] as num?)?.toInt();
    return aya != null && userDefs.zodiacMode == 'actual_sky'
        ? userDefs.copyWith(zodiacMode: 'sidereal', siderealAyanamsa: aya)
        : userDefs;
  }

  void _applySettingsProfile(DefaultChartSettingsConfig next) {
    _showAspects = next.showAspectsDefault;
    _showLots = next.showLotsDefault;
    _arabicPartsEnabled = next.showArabicPartsDefault;
    _pinnedArabicPartIds = Set<String>.from(next.pinnedArabicPartIds);
    _showArabicPartsOnWheel =
        next.showArabicPartsDefault && next.pinnedArabicPartIds.isNotEmpty;
    _showFixedStarsOnWheel = next.showFixedStarsDefault;
    _fixedStarCatalog = next.fixedStarCatalog;
    _fixedStarOrbDeg = next.fixedStarOrbDeg;
    _fixedStarConjunctionsOnly = next.fixedStarConjunctionsOnly;
    _pinnedFixedStarIds = Set<String>.from(next.pinnedFixedStarIds);
    _showAsteroidsOnWheel = next.showAsteroidsOverlayDefault;
    _asteroidTier = next.asteroidCatalogTier;
    _asteroidOrbDeg = next.asteroidOrbDeg;
    _asteroidConjunctionsOnly = next.asteroidConjunctionsOnly;
    _pinnedAsteroidIds = Set<int>.from(next.pinnedAsteroidIds);
    final explicitShowTransits = _caseData?['showTransits'] as bool?;
    _showTransitsOverlay = _isNatalTransitContext
        ? (explicitShowTransits ?? next.showTransitsDefault)
        : (explicitShowTransits == true);
    final aya = next.effectiveSiderealAyanamsa;
    _winding?.updateSettings(
      hsys: next.houseSystem,
      siderealAyanamsa: aya,
      clearAyanamsa: aya == null,
      clearSiderealConfig: next.zodiacMode != 'sidereal',
      bodyIds: next.effectiveBodyIds(),
      chartOptions: next.toWire(),
    );
    if (_winding != null) {
      _refreshPinnedTransitRings(_winding!);
      if (_shouldShowBakedDashas(_winding!)) {
        _refreshChartDasha(_winding!);
      }
      if (_arabicPartsEnabled) _refreshArabicParts(notify: false);
      if (_showFixedStarsOnWheel) _refreshFixedStars(notify: false);
      if (_showAsteroidsOnWheel || _activeTab == 7) {
        _refreshAsteroids(notify: false);
      }
    }
  }

  void _toggleSettingsSource() {
    if (!_hasReceivedSettings) return;
    setState(() {
      _preferUserDefaults = !_preferUserDefaults;
      _chartStyleOverride = null;
      _vedicLabelStyleOverride = null;
      _showNakshatrasOverride = null;
      _mansionsOverride = null;
      _caseData = <String, dynamic>{
        ...(_caseData ?? const {}),
        'preferUserDefaults': _preferUserDefaults,
      };
      _applySettingsProfile(_effectiveBaseSettings);
    });
    final cid = _currentCaseId;
    final chId = _currentChartId;
    if (cid != null && chId != null && ParabolaBridge.isAvailable) {
      try {
        ParabolaBridge().updateChartMetadata(
          caseId: cid,
          chartId: chId,
          preferUserDefaults: _preferUserDefaults,
        );
      } catch (_) {}
    }
  }

  String get _effectiveChartStyle {
    // Square charts are made of 30° signs, which the actual sky does not have. Its wheel is ringed
    // with the constellations instead; the strip stays the first view unless the wheel was chosen
    // (here or in the defaults) or a second chart goes around it, which only a wheel can show.
    if (_isSky) {
      final chosen = _chartStyleOverride ??
          (_biwheelOuterChartArgs != null ||
                  AppThemeController.instance.defaultChartSettings.zodiacMode == 'actual_sky'
              ? (_biwheelOuterChartArgs != null ? 'western_wheel' : _effectiveBaseSettings.chartStyle)
              : 'actual_sky');
      return chosen == 'western_wheel' && _skyRing != null ? chosen : 'actual_sky';
    }
    final raw = _chartStyleOverride ??
        (_preferUserDefaults
            ? _effectiveBaseSettings.chartStyle
            : ((_caseData?['chartStyle'] as String?) ??
                _effectiveBaseSettings.chartStyle));
    return const {'vedic_north', 'vedic_south', 'actual_sky'}.contains(raw)
        ? raw
        : 'western_wheel';
  }

  bool get _isSky =>
      _winding?.isActualSky == true || _effectiveBaseSettings.zodiacMode == 'actual_sky';

  /// The constellations around this chart's wheel; null when its longitudes are not places on the
  /// ecliptic (a harmonic or an equatorial chart), so only the strip is true.
  List<EclipticSpan>? get _skyRing {
    final w = _winding;
    final o = w?.chartOptions;
    if (w == null || !_isSky || ((o?['harmonicNumber'] as num?) ?? 1) > 1 || o?['planeMode'] == 'equatorial_ra') {
      return null;
    }
    return constellationRing(w.currentJd);
  }

  /// Decans, bounds and nakshatras divide signs, so a wheel of the sky keeps the plain ring.
  String get _ringStyle => _isSky ? 'standard' : _effectiveBaseSettings.zodiacRingStyle;

  ActualSkyFrame? _skyFrame;
  String? _skyFrameKey;
  int? _skyYear;

  Widget _buildActualSkyView(WindingController w, double size) {
    final key = '${w.currentJd}|${w.lat}|${w.lon}|${w.hasLocation}|${w.bodyIds.join(',')}';
    if (key != _skyFrameKey) {
      _skyFrameKey = key;
      // Stars and boundaries drift 50″ a year: within one year only the bodies are asked for.
      final year = w.currentJd ~/ 365.25;
      final kept = _skyYear == year ? _skyFrame : null;
      _skyYear = year;
      Map<String, dynamic>? raw;
      try {
        raw = ParabolaBridge.isAvailable
            ? ParabolaBridge().getActualSkyFrame(
                jdUt: w.currentJd,
                lat: w.hasLocation ? w.lat : null,
                lon: w.hasLocation ? w.lon : null,
                topocentric: w.hasLocation,
                bodyIds: w.bodyIds,
                bandDeg: 90,
                bodiesOnly: kept != null,
              )
            : null;
      } catch (_) {}
      _skyFrame = raw == null ? null : ActualSkyFrame.fromWire(raw, backdrop: kept);
    }
    final frame = _skyFrame;
    final sel = _selectedPlanetIndex;
    final focusId = sel != null && sel < w.planets.length
        ? (w.planets[sel]['id'] as num?)?.toInt()
        : null;
    return SizedBox(
      key: const Key('chart_actual_sky_view'),
      width: size,
      height: size,
      child: frame == null
          ? Center(
              child: Text(_l.chartActualSkyUnavailable,
                  style: TextStyle(color: AppTheme.textMuted)),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ActualSkyBand(
                frame: frame,
                focusBodyId: focusId,
                onOpenStar: (id) => showKnowledgebaseArticleSheet(context, slug: 'kb://stars/$id'),
              ),
            ),
    );
  }

  String get _effectiveVedicLabelStyle {
    final raw = _vedicLabelStyleOverride ??
        (_preferUserDefaults
            ? _effectiveBaseSettings.vedicPlanetLabelStyle
            : ((_caseData?['vedicPlanetLabelStyle'] as String?) ??
                _effectiveBaseSettings.vedicPlanetLabelStyle));
    return normalizeVedicLabelStyle(raw);
  }

  bool get _effectiveShowNakshatras {
    if (_isSky) return false;
    final defs = _effectiveBaseSettings;
    final fromCase = _caseData?['showNakshatras'];
    if (_showNakshatrasOverride != null) return _showNakshatrasOverride!;
    if (!_preferUserDefaults && fromCase is bool) return fromCase;
    return defs.showNakshatrasDefault || defs.zodiacRingStyle == 'nakshatras';
  }

  String get _effectiveMansions =>
      _mansionsOverride ?? _effectiveBaseSettings.lunarMansions;

  /// Where the lunar mansions begin on this chart; null when they are off, or
  /// when the chart's longitudes are not places in the sky (a varga, a harmonic
  /// or an equatorial chart).
  List<double>? _mansionStartsFor(WindingController w) {
    final o = w.chartOptions;
    if (w.vargaDivision != 'D1' ||
        ((o?['harmonicNumber'] as num?) ?? 1) > 1 ||
        o?['planeMode'] == 'equatorial_ra') {
      return null;
    }
    return mansionStarts(_effectiveMansions,
        jdUt: w.currentJd, ayanamsaDeg: w.ayanamsaDeg);
  }

  double _effectiveNakshatraOffset(WindingController w) =>
      w.isSidereal ? 0.0 : w.lahiriAyanamsaDeg;

  bool _shouldShowBakedDashas(WindingController w) =>
      !w.isActualSky &&
      (w.isSidereal || _effectiveChartStyle.startsWith('vedic_'));

  void _syncChartDashaSubscription() {
    final cid = _currentCaseId;
    final chId = _currentChartId;
    if (cid == null || chId == null || !ParabolaBridge.isAvailable) return;
    try {
      final prefs = ParabolaBridge().getNotificationPreferences();
      final ov = prefs.perChartOverrides['$cid:$chId'];
      _dashaSubscribed = prefs.categories.dashaShifts && (ov?.enabled ?? false);
    } catch (_) {}
  }

  Future<void> _refreshChartDasha(WindingController w) async {
    if (!mounted ||
        !ParabolaBridge.isAvailable ||
        _loadingChartDasha ||
        !_shouldShowBakedDashas(w)) {
      return;
    }
    final defs = _effectiveBaseSettings;
    final refJd = w.isWound ? w.currentJd : nowUtcJd();
    final aya = w.siderealAyanamsa;
    setState(() => _loadingChartDasha = true);
    try {
      final res = await compute(
        dashaTimelineIsolateEntry,
        DashaTimelineArgs(
          jdUt: w.natalJd,
          lat: w.hasLocation ? w.lat : null,
          lon: w.hasLocation ? w.lon : null,
          hsys: w.hsys,
          system: defs.dashaSystem,
          yearBasis: defs.dashaYearBasis,
          seed: 'moon',
          maxLevel: 2,
          spanYears: defs.dashaSystem == 'yogini' ? 108.0 : 120.0,
          referenceJdUt: refJd,
          siderealAyanamsa: aya,
          siderealConfig: w.siderealConfig,
        ),
      );
      if (!mounted || _winding != w) return;
      setState(() {
        if (res != null) _liveDashaTimeline = res;
        _lastDashaRefJd = refJd;
        _lastDashaAyanamsa = aya;
        _loadingChartDasha = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadingChartDasha = false);
      }
    }
  }

  Future<void> _toggleChartDashaSubscription(WindingController w) async {
    final cid = _currentCaseId;
    final chId = _currentChartId;
    if (cid == null || chId == null) {
      await Navigator.pushNamed(context, '/notifications');
      return;
    }
    if (!ParabolaBridge.isAvailable) return;
    final defs = _effectiveBaseSettings;
    final next = !_dashaSubscribed;
    try {
      ParabolaBridge().subscribeChartDashaAlerts(
        caseId: cid,
        chartId: chId,
        enabled: next,
        system: defs.dashaSystem,
        yearBasis: defs.dashaYearBasis,
      );
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _dashaSubscribed = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            next
                ? _l.chartDashaAlertsSubscribed(defs.dashaSystem)
                : _l.chartDashaAlertsUnsubscribed,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.chartDashaAlertsError('$e'))),
      );
    }
  }

  void _initChartTimeline() {
    final w = _winding;
    final data = _caseData;
    if (w == null || data == null) return;
    final smart = buildSmartChartTimelineSpec(
      baseJdUt: w.natalJd,
      focusJd: (data['transitFocusJd'] as num?)?.toDouble(),
      chartType: (data['type'] as String?) ?? (data['chartType'] as String?),
      caseCategory: data['caseCategory'] as String?,
      hasLocation: w.hasLocation,
      hasHouses: w.hasHouses,
      isLiveSky: data['isLiveSky'] == true,
      caseId: data['caseId'] as String?,
      lat: w.lat,
      lon: w.lon,
      locationName: data['location'] as String?,
      hsys: w.hsys,
      siderealAyanamsa: w.siderealAyanamsa,
      siderealConfig: w.siderealConfig,
      lifeSpanYears: _lifeSpanYears,
      label: resolveChartTitle(data, fallback: 'Base Chart'),
    );
    _biwheelScrubMode = smart.defaultBiwheelMode;
    _isNatalTransitContext = smart.defaultBiwheelMode;
    _canToggleTransits = data['isLiveSky'] != true;
    final explicitShowTransits = data['showTransits'] as bool?;
    final defaultShowTransits = _effectiveBaseSettings.showTransitsDefault;
    _showTransitsOverlay = _isNatalTransitContext
        ? (explicitShowTransits ?? defaultShowTransits)
        : (explicitShowTransits == true);
    _timeline?.removeListener(_onTimelineChanged);
    _timeline?.dispose();
    final ctrl = TimelineController(
      initialSpec: smart.spec,
      initialJd: smart.initialJd,
    );
    _lastAppliedTimelineJd = ctrl.currentJd;
    ctrl.addListener(_onTimelineChanged);
    _timeline = ctrl;
    _timelineBootstrapped = false;
    if (!_isNatalTransitContext || _showTransitsOverlay) {
      Future.microtask(() {
        if (!mounted || _timeline != ctrl || _timelineBootstrapped) return;
        _timelineBootstrapped = true;
        ctrl.loadSpec(smart.spec, initialJd: smart.initialJd);
      });
    }
  }

  void _setShowTransitsOverlay(bool enabled) {
    final w = _winding;
    final tl = _timeline;
    if (!enabled) {
      setState(() {
        _showTransitsOverlay = false;
      });
      return;
    }
    setState(() {
      _showTransitsOverlay = true;
      _biwheelScrubMode = true;
      _timelineCollapsed = false;
    });
    if (tl == null) return;
    if (tl.spec.referenceCharts.isEmpty && w != null) {
      _timelineBootstrapped = true;
      tl.loadSpec(
        tl.spec.copyWith(
          referenceJdUt: w.natalJd,
          referenceCharts: [
            TimelineReferenceChartModel(
              id: 'base',
              label: resolveChartTitle(_caseData, fallback: 'Base Chart'),
              jdUt: w.natalJd,
              hasLocation: w.hasLocation && w.hasHouses,
              lat: w.lat,
              lon: w.lon,
              hsys: w.hsys,
            ),
          ],
          activityMode: 'transits',
        ),
        initialJd: tl.currentJd,
      );
    } else if (!_timelineBootstrapped) {
      _timelineBootstrapped = true;
      tl.loadSpec(tl.spec, initialJd: tl.currentJd);
    }
    if (w != null && w.vargaDivision != 'D1') _loadVargaTransits(w);
  }

  /// Projects the current transit moment onto the displayed divisional chart
  /// so the outer ring carries varga longitudes, houses from the varga lagna,
  /// and conjunctions to the varga lagna / its lord.
  Future<void> _loadVargaTransits(WindingController w) async {
    final cid = _currentCaseId;
    final chid = _currentChartId;
    final div = w.vargaDivision;
    if (cid == null ||
        chid == null ||
        div == 'D1' ||
        !_showTransitsOverlay ||
        _biwheelOuterChartArgs != null ||
        !ParabolaBridge.isAvailable) {
      return;
    }
    final date =
        _biwheelScrubMode ? (_timeline?.currentJd ?? w.currentJd) : w.currentJd;
    final key = '$cid:$chid:$div:${date.toStringAsFixed(2)}';
    if (_vargaTransitKey == key || _vargaTransitLoading) return;
    _vargaTransitLoading = true;
    try {
      final report = ParabolaBridge().transitVargaOverlay(
        caseId: cid,
        chartId: chid,
        varga: div,
        date: date,
        windowDays: 1.0,
      );
      if (!mounted) return;
      _vargaTransitReport = report;
      _vargaTransitKey = key;
    } catch (_) {
      if (!mounted) return;
      _vargaTransitReport = null;
      _vargaTransitKey = null;
    } finally {
      _vargaTransitLoading = false;
    }
    if (mounted) setState(() {});
  }

  void _onTimelineChanged() {
    final tl = _timeline;
    final w = _winding;
    if (!mounted || tl == null || w == null) return;
    if (_isNatalTransitContext && !_showTransitsOverlay) {
      // On a saved chart the timeline is a transit tool. Moving it is an
      // unambiguous "show me transits" request, so reveal the outer wheel
      // instead of silently ignoring the scrub.
      final jd = tl.currentJd;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _showTransitsOverlay || _timeline != tl) return;
        _revealTransitsForMoment(jd);
      });
      return;
    }
    if (!_biwheelScrubMode) {
      final frame = tl.currentFrame;
      final prev = _lastAppliedTimelineJd;
      if (frame != null &&
          (prev == null || (tl.currentJd - prev).abs() > 1e-6)) {
        _lastAppliedTimelineJd = tl.currentJd;
        w.applyTimelineFrame(frame);
      }
    }
    if (_showTransitsOverlay && w.vargaDivision != 'D1') {
      _loadVargaTransits(w);
    }
    setState(() {});
  }

  /// Shows the outer transit wheel for a saved/natal chart and parks the
  /// timeline at [jd] so the wheel matches the moment the person picked.
  void _revealTransitsForMoment(double jd) {
    if (!_isNatalTransitContext) return;
    if (!_showTransitsOverlay) _setShowTransitsOverlay(true);
    final tl = _timeline;
    if (tl == null) return;
    if (jd >= tl.spec.jdStartUt && jd <= tl.spec.jdEndUt) {
      tl.seekJd(jd);
    }
  }

  void _syncCastStage() {
    if (!ParabolaFeatureGates.castingEnabled) return;
    final w = _winding;
    if (w == null || !mounted) return;
    _syncStageFollow();
    CastSessionService.instance.syncFromWindingController(
      w,
      chartTitle: resolveChartTitle(_caseData, fallback: 'Chart'),
      locationName: (_caseData?['location'] as String?) ?? 'Observatory',
    );
  }

  /// Tells the copy of this chart on the TV which moment and planet to show.
  void _syncStageFollow() {
    final w = _winding;
    if (w == null || !mounted) return;
    StageFollow.instance.setChart((
      jd: _isNatalTransitContext && _showTransitsOverlay ? _timeline?.currentJd ?? w.currentJd : w.currentJd,
      transits: _showTransitsOverlay,
      selected: _selectedPlanetIndex,
    ));
  }

  Map<String, dynamic> _natalNavArgs() {
    final chartData = _caseData!['chartData'] as Map<String, dynamic>? ?? {};
    final jd = (chartData['jdUt'] as num?)?.toDouble() ??
        (chartData['jd_ut'] as num?)?.toDouble() ??
        (_caseData!['jdUt'] as num?)?.toDouble() ??
        (_caseData!['jd_ut'] as num?)?.toDouble() ??
        _winding?.natalJd ??
        2451545.0;
    final lat = (chartData['lat'] as num?)?.toDouble() ??
        (_caseData!['lat'] as num?)?.toDouble() ??
        0.0;
    final lon = (chartData['lon'] as num?)?.toDouble() ??
        (_caseData!['lon'] as num?)?.toDouble() ??
        0.0;
    return {
      'jdUt': jd,
      'jd': jd,
      'lat': lat,
      'lon': lon,
      'hsys': _winding?.hsys ?? 'W',
      'bodyIds': _winding?.bodyIds ?? kPlanetIds,
      'isDayBirth': _winding?.isDayChart ?? true,
      'hasLocation': _winding?.hasLocation ?? true,
      if (_winding?.siderealAyanamsa != null)
        'siderealAyanamsa': _winding!.siderealAyanamsa,
      if (_winding?.siderealConfig != null)
        'siderealConfig': _winding!.siderealConfig,
      if (_caseData!['caseId'] != null) 'caseId': _caseData!['caseId'],
      if (_caseData!['chartId'] != null) 'chartId': _caseData!['chartId'],
      if (_caseData!['caseTitle'] != null)
        'caseTitle': _caseData!['caseTitle'],
      if (_caseData!['location'] != null) 'location': _caseData!['location'],
      if (_caseData!['year'] != null) 'year': _caseData!['year'],
      'label': resolveChartTitle(_caseData, fallback: 'Chart'),
      'name': resolveChartTitle(_caseData, fallback: 'Chart'),
    };
  }

  void _shareChartViaQr() {
    final w = _winding;
    final data = _caseData ?? const <String, dynamic>{};
    final caseId = data['caseId'] as String?;
    final chartId = data['chartId'] as String?;
    final label = resolveChartTitle(data, fallback: 'Chart');

    final jd = w?.currentJd ??
        ((data['chartData'] as Map?)?['jdUt'] as num?)?.toDouble() ??
        ((data['chartData'] as Map?)?['jd_ut'] as num?)?.toDouble() ??
        (data['jdUt'] as num?)?.toDouble() ??
        (data['jd_ut'] as num?)?.toDouble() ??
        nowUtcJd();
    final dt = jdToUtcDateTime(jd);
    final locRaw = (data['location'] as String?)?.trim() ?? '';
    final locKnown = locRaw.isNotEmpty &&
        locRaw != 'Unknown Location' &&
        locRaw != 'Unknown Location (Houseless)';
    final hasLoc = w?.hasLocation ?? locKnown;
    final chartMap = data['chartData'] as Map<String, dynamic>?;
    final lat = hasLoc
        ? (w?.lat ??
            (chartMap?['lat'] as num?)?.toDouble() ??
            (data['lat'] as num?)?.toDouble())
        : null;
    final lon = hasLoc
        ? (w?.lon ??
            (chartMap?['lon'] as num?)?.toDouble() ??
            (data['lon'] as num?)?.toDouble())
        : null;
    final hsys = w?.hsys ?? (data['hsys'] as String?) ?? 'W';
    final ay = w?.siderealAyanamsa ?? (data['siderealAyanamsa'] as num?)?.toInt();
    final stickerCtx = <String, dynamic>{
      'jdUt': jd,
      'hasLocation': hasLoc,
      'lat': ?lat,
      'lon': ?lon,
      'hsys': hsys,
      'siderealAyanamsa': ?ay,
      if (w?.siderealConfig != null || data['siderealConfig'] != null)
        'siderealConfig': w?.siderealConfig ?? data['siderealConfig'],
      'title': w?.isWound == true ? '$label (Wound)' : label,
    };

    if (caseId != null &&
        chartId != null &&
        (w == null || !w.isWound)) {
      showQrShareSheet(
        context,
        caseId: caseId,
        chartId: chartId,
        fallbackTitle: label,
        stickerContext: stickerCtx,
      );
      return;
    }

    showQrShareSheet(
      context,
      fallbackTitle: label,
      stickerContext: stickerCtx,
      chartInput: {
        'label': w?.isWound == true ? '$label (Wound)' : label,
        'role': (data['role'] as String?) ??
            (const {'event', 'election'}.contains(data['type']) ? 'event' : 'natal'),
        if (data['pronouns'] is String && (data['pronouns'] as String).isNotEmpty)
          'pronouns': data['pronouns'],
        'jdUt': jd,
        'year': dt.year,
        'month': dt.month,
        'day': dt.day,
        'timeType': 'EXACT',
        'timeStr':
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}',
        if (locKnown) 'locationName': locRaw,
        'timezone': 'UTC',
        'lat': ?lat,
        'lon': ?lon,
        'hasLocation': hasLoc,
        'hsys': hsys,
        'siderealAyanamsa': ?ay,
        if (w?.siderealConfig != null) 'siderealConfig': w!.siderealConfig,
      },
    );
  }

  /// On the TV: moves this chart to the moment the phone's chart shows.
  void _followPhoneChart() {
    final f = CastStageHost.chart.value;
    final w = _winding;
    if (!mounted || f == null || f == _followedChart || w == null || w.isLoading) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (_isNatalTransitContext && _timeline == null) return;
    _followedChart = f;
    if (_isNatalTransitContext && f.transits != _showTransitsOverlay) {
      _setShowTransitsOverlay(f.transits);
    }
    final i = f.selected;
    setState(() => _selectedPlanetIndex = i != null && i < w.planets.length ? i : null);
    if ((w.currentJd - f.jd).abs() <= 1e-6) return;
    if (_isNatalTransitContext && !f.transits) return; // The birth moment itself.
    final tl = _timeline;
    if (tl != null && f.jd >= tl.spec.jdStartUt && f.jd <= tl.spec.jdEndUt) {
      tl.seekJd(f.jd);
    } else {
      w.jumpToJd(f.jd);
    }
  }

  void _onWorkspaceEpochSignal() {
    final w = _winding;
    final tid = widget.tabId;
    if (!mounted || w == null || tid == null) return;
    final tab = WorkspaceTabManager.instance.tabs
        .where((t) => t.id == tid)
        .firstOrNull;
    if (tab == null || !tab.linkedTime) return;
    final sig = WorkspaceTabManager.instance.epochBus.value;
    if (sig == null ||
        sig.sourceTabId == tid ||
        sig.seq == _lastSeenEpochSeq) {
      return;
    }
    _lastSeenEpochSeq = sig.seq;
    if ((w.currentJd - sig.jdUt).abs() <= 1e-6) return;
    _applyingSyncedEpoch = true;
    w.jumpToJd(sig.jdUt).whenComplete(() {
      _applyingSyncedEpoch = false;
    });
  }

  List<Map<String, dynamic>> _computeComparisonCrossAspects(
    List<Map<String, dynamic>> inner,
    List<Map<String, dynamic>> outer,
  ) {
    final out = <Map<String, dynamic>>[];
    const targets = [
      ('Conjunction', 0.0, 6.0),
      ('Opposition', 180.0, 6.0),
      ('Trine', 120.0, 5.0),
      ('Square', 90.0, 5.0),
      ('Sextile', 60.0, 4.0),
      ('Quincunx', 150.0, 2.5),
    ];
    for (final pA in inner) {
      final nameA = pA['name'] as String?;
      final lonA = (pA['lon'] as num?)?.toDouble();
      if (nameA == null || lonA == null) continue;
      for (final pB in outer) {
        final nameB = pB['name'] as String?;
        final lonB = (pB['lon'] as num?)?.toDouble();
        if (nameB == null || lonB == null) continue;
        var diff = (lonA - lonB).abs() % 360.0;
        if (diff > 180.0) diff = 360.0 - diff;
        for (final (aspName, angle, maxOrb) in targets) {
          final orb = (diff - angle).abs();
          if (orb <= maxOrb) {
            out.add({
              'bodyA': nameA,
              'bodyB': nameB,
              'aspectName': aspName,
              'orbDeg': orb,
              'certain': true,
            });
            break;
          }
        }
      }
    }
    return out;
  }

  void _loadComparisonBiwheel() {
    final outer = _biwheelOuterChartArgs;
    final w = _winding;
    if (outer == null || w == null) return;

    List<Map<String, dynamic>> outerList = const [];
    final presetPlanets = outer['planets'];
    if (presetPlanets is List && presetPlanets.isNotEmpty) {
      outerList = presetPlanets
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList();
    } else if (ParabolaBridge.isAvailable) {
      final cd = outer['chartData'] is Map
          ? (outer['chartData'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final outerJd = (cd['jdUt'] as num?)?.toDouble() ??
          (cd['jd_ut'] as num?)?.toDouble() ??
          (outer['jdUt'] as num?)?.toDouble() ??
          nowUtcJd();
      final fallbackLoc = UserLocationService.instance.currentLocation;
      final outerLat = (cd['lat'] as num?)?.toDouble() ??
          (outer['lat'] as num?)?.toDouble() ??
          fallbackLoc.lat;
      final outerLon = (cd['lon'] as num?)?.toDouble() ??
          (outer['lon'] as num?)?.toDouble() ??
          fallbackLoc.lon;
      final outerHsys = (cd['hsys'] as String?) ??
          (outer['hsys'] as String?) ??
          'W';
      final defs = _effectiveBaseSettings;
      try {
        final res = ParabolaBridge().getChartAnalysis(
          jdUt: outerJd,
          lat: outerLat,
          lon: outerLon,
          hsys: outerHsys,
          bodyIds: defs.effectiveBodyIds(),
          chartOptions: defs.toWire(),
        );
        final rawPlanets = (res?['planets'] as List?) ?? const [];
        outerList = rawPlanets
            .whereType<Map>()
            .map((raw) {
              final m = raw.cast<String, dynamic>();
              final name = (m['name'] as String?) ?? '?';
              return <String, dynamic>{
                ...m,
                'glyph': (m['glyph'] as String?) ?? bodyGlyph(name),
              };
            })
            .toList();
      } catch (_) {}
    }

    final cross = outerList.isNotEmpty
        ? _computeComparisonCrossAspects(w.planets, outerList)
        : const <Map<String, dynamic>>[];

    if (mounted) {
      setState(() {
        _comparisonOuterPlanets = outerList;
        _comparisonCrossAspects = cross;
      });
    }
  }

  List<Color> get _pinnedRingColors => [
        AppTheme.secondary,
        AppTheme.gold,
        AppTheme.success,
      ];

  Map<String, dynamic> _buildWoundRingChartArgs(
    WindingController w, {
    required double woundJd,
    required String label,
    required List<Map<String, dynamic>> planets,
  }) {
    final dt = jdToUtcDateTime(woundJd);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final isoDate =
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    return <String, dynamic>{
      'label': label,
      'date': isoDate,
      'time': '$hh:$mm UTC',
      'timezone': 'UTC',
      'type': 'transit',
      'role': 'transit',
      'hsys': w.hsys,
      'hasLocation': w.hasLocation,
      if (w.hasLocation && _caseData?['location'] != null)
        'location': _caseData!['location'],
      if (w.siderealAyanamsa != null) 'siderealAyanamsa': w.siderealAyanamsa,
      if (w.siderealConfig != null) 'siderealConfig': w.siderealConfig,
      if (_currentChartId != null) 'derivedFromChartId': _currentChartId,
      'sourceFormat': 'parabola_wound_transit_ring',
      'planets': planets,
      'chartData': {
        'jdUt': woundJd,
        if (w.hasLocation) 'lat': w.lat,
        if (w.hasLocation) 'lon': w.lon,
        'hsys': w.hsys,
        if (w.hasLocation && _caseData?['location'] != null)
          'location': _caseData!['location'],
        if (w.siderealAyanamsa != null) 'siderealAyanamsa': w.siderealAyanamsa,
        if (w.siderealConfig != null) 'siderealConfig': w.siderealConfig,
      },
    };
  }

  _PinnedOuterTransitRing _evaluatePinnedRingData({
    required WindingController w,
    required double woundJd,
    required String fallbackUtc,
    required List<Map<String, dynamic>> fallbackPlanets,
    required Color color,
    String? existingId,
    String? existingLabel,
    String? savedChartId,
    String? savedCaseId,
  }) {
    final baseTitle = resolveChartTitle(_caseData, fallback: 'Natal Chart');
    List<Map<String, dynamic>> ringPlanets =
        fallbackPlanets.map((p) => decoratePlanetMapForWheel(p)).toList();
    List<Map<String, dynamic>> cross = const [];
    List<Map<String, dynamic>> placements = const [];
    var ringUtc = fallbackUtc;

    if (ParabolaBridge.isAvailable) {
      try {
        final built = ParabolaBridge().buildTransitRing({
          'baseJdUt': w.natalJd,
          'transitJdUt': woundJd,
          'hasLocation': w.hasLocation,
          'lat': w.lat,
          'lon': w.lon,
          'hsys': w.hsys,
          if (w.siderealAyanamsa != null) 'siderealAyanamsa': w.siderealAyanamsa,
          if (w.siderealConfig != null) 'siderealConfig': w.siderealConfig,
          'bodyIds': w.bodyIds,
          'chartOptions': w.effectiveChartOptions(),
          if (existingLabel != null && existingLabel.trim().isNotEmpty)
            'ringLabel': existingLabel.trim(),
        });
        if (built != null) {
          final tAnalysis = (built['transitAnalysis'] as Map?)?.cast<String, dynamic>();
          final rawPlanets = (tAnalysis?['planets'] as List?) ?? const [];
          if (rawPlanets.isNotEmpty) {
            ringPlanets = rawPlanets
                .whereType<Map>()
                .map((m) => decoratePlanetMapForWheel(m.cast<String, dynamic>()))
                .toList();
          }
          final tUtc = (built['transitUtcDatetime'] as String?)?.trim();
          if (tUtc != null && tUtc.isNotEmpty) {
            ringUtc = tUtc;
          }
          final rawCross = (built['crossAspects'] as List?) ?? const [];
          cross = rawCross
              .whereType<Map>()
              .map((m) => m.cast<String, dynamic>())
              .toList();
          final rawPlacements = (built['transitInBaseHouses'] as List?) ?? const [];
          placements = rawPlacements
              .whereType<Map>()
              .map((m) => m.cast<String, dynamic>())
              .toList();
        }
      } catch (_) {}
    }

    // Ring labels are for people: the base chart's local civil time.
    ringUtc = formatChartMoment(woundJd,
        lat: w.lat, lon: w.lon, hasLocation: w.hasLocation);
    final resolvedLabel = existingLabel ?? '$baseTitle Transit ($ringUtc)';
    if (cross.isEmpty && ringPlanets.isNotEmpty && w.planets.isNotEmpty) {
      cross = _computeComparisonCrossAspects(ringPlanets, w.planets)
        ..sort(
          (a, b) => ((a['orbDeg'] as num?)?.toDouble() ?? 99.0)
              .compareTo((b['orbDeg'] as num?)?.toDouble() ?? 99.0),
        );
    }

    return _PinnedOuterTransitRing(
      id: existingId ?? 'pinned_ring_${++_pinnedRingSeq}',
      label: resolvedLabel,
      jdUt: woundJd,
      utcDatetime: ringUtc,
      chartArgs: _buildWoundRingChartArgs(
        w,
        woundJd: woundJd,
        label: resolvedLabel,
        planets: ringPlanets,
      ),
      planets: ringPlanets,
      crossAspects: cross,
      transitInBaseHouses: placements,
      color: color,
      savedChartId: savedChartId,
      savedCaseId: savedCaseId,
    );
  }

  Future<void> _addWoundChartAsOuterTransitRing(WindingController w) async {
    if (!w.isWound) return;
    final woundJd = w.currentJd;
    final woundUtc =
        w.utcDatetime.isNotEmpty ? w.utcDatetime : formatJdUtc(woundJd);
    final fallbackPlanets =
        w.planets.map((p) => Map<String, dynamic>.from(p)).toList();

    final existingIdx = _pinnedTransitRings
        .indexWhere((r) => (r.jdUt - woundJd).abs() < 1e-5);
    final color = existingIdx >= 0
        ? _pinnedTransitRings[existingIdx].color
        : _pinnedRingColors[
            _pinnedTransitRings.length % _pinnedRingColors.length];
    final nextRing = _evaluatePinnedRingData(
      w: w,
      woundJd: woundJd,
      fallbackUtc: woundUtc,
      fallbackPlanets: fallbackPlanets,
      color: color,
      existingId: existingIdx >= 0 ? _pinnedTransitRings[existingIdx].id : null,
      savedChartId:
          existingIdx >= 0 ? _pinnedTransitRings[existingIdx].savedChartId : null,
      savedCaseId:
          existingIdx >= 0 ? _pinnedTransitRings[existingIdx].savedCaseId : null,
    );

    setState(() {
      if (existingIdx >= 0) {
        _pinnedTransitRings[existingIdx] = nextRing;
      } else {
        if (_pinnedTransitRings.length >= 3) {
          _pinnedTransitRings.removeAt(0);
        }
        _pinnedTransitRings.add(nextRing);
      }
    });

    final ringIdx = _pinnedTransitRings.indexWhere((r) => r.id == nextRing.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _l.chartOuterRingAdded(woundUtc),
          overflow: TextOverflow.ellipsis,
        ),
        action: ringIdx >= 0
            ? SnackBarAction(
                label: nextRing.isSaved ? _l.chartSaved : _l.actionSave,
                onPressed: () {
                  if (!nextRing.isSaved && mounted) {
                    _savePinnedTransitRing(w, ringIdx);
                  }
                },
              )
            : null,
      ),
    );

    // Restore original birth chart onto the inner wheel cleanly.
    if (w.isWound) {
      await w.jumpToJd(w.natalJd);
    }
  }

  Future<void> _savePinnedTransitRing(WindingController w, int index) async {
    if (index < 0 || index >= _pinnedTransitRings.length) return;
    final ring = _pinnedTransitRings[index];
    if (_currentCaseId != null) {
      final entry = await CaseTabSessionManager.instance.deriveChartAndOpenTab(
        context: context,
        caseId: _currentCaseId,
        caseTitle: _currentCaseTitle,
        sourceChartId: _currentChartId,
        label: ring.label,
        jdUt: ring.jdUt,
        lat: w.lat,
        lon: w.lon,
        hasLocation: w.hasLocation,
        locationName: _caseData?['location'] as String?,
        hsys: w.hsys,
        siderealAyanamsa: w.siderealAyanamsa,
        siderealConfig: w.siderealConfig,
        role: 'transit',
        sourceFormat: 'parabola_wound_transit_ring',
        navigate: false,
      );
      if (!mounted) return;
      setState(() {
        ring.savedChartId = entry.chartId ?? 'saved_${ring.id}';
        ring.savedCaseId = _currentCaseId;
      });
      widget.onAttachmentChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _l.chartOuterRingSaved(ring.label),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      return;
    }

    await showSaveOrAttachChartSheet(
      context,
      chartArgs: ring.chartArgs,
      tabId: null,
      onAttachmentUpdated: ({
        String? caseId,
        String? caseTitle,
        String? chartId,
        String? label,
        required bool isSaved,
      }) {
        if (!mounted || !isSaved) return;
        setState(() {
          ring.savedChartId = chartId ?? 'saved_${ring.id}';
          ring.savedCaseId = caseId;
        });
      },
      onChanged: () {
        if (!mounted) return;
        widget.onAttachmentChanged?.call();
        setState(() {});
      },
    );
  }

  Future<void> _openPinnedTransitRingInTab(
    WindingController w,
    int index,
  ) async {
    if (index < 0 || index >= _pinnedTransitRings.length) return;
    final ring = _pinnedTransitRings[index];
    if (_currentCaseId != null) {
      final entry = CaseTabSessionManager.instance.openOrFocusTab(
        caseId: _currentCaseId,
        caseTitle: _currentCaseTitle,
        chartArgs: ring.chartArgs,
        label: ring.label,
        chartId: ring.savedChartId,
        role: 'transit',
        derivedFromChartId: _currentChartId,
        sourceFormat: 'parabola_wound_transit_ring',
        isSaved: ring.isSaved,
        forceNewTab: true,
      );
      await Navigator.pushNamed(
        context,
        '/tabbed_charts',
        arguments: {
          'caseId': _currentCaseId,
          if (_currentCaseTitle != null) 'caseTitle': _currentCaseTitle,
          'focusTabId': entry.tabId,
        },
      );
      return;
    }
    if (AppThemeController.instance.multiTabEnabled &&
        WorkspaceTabManager.instance.tabs.isNotEmpty) {
      WorkspaceTabManager.instance.openTab(
        route: '/chart_view',
        kind: 'chart',
        title: ring.label,
        args: ring.chartArgs,
        forceNew: true,
        activate: true,
      );
      return;
    }
    await Navigator.pushNamed(
      context,
      '/chart_view',
      arguments: ring.chartArgs,
    );
  }

  void _removePinnedTransitRing(int index) {
    if (index < 0 || index >= _pinnedTransitRings.length) return;
    final before = [..._pinnedTransitRings];
    setState(() {
      _pinnedTransitRings.removeAt(index);
    });
    _offerRingUndo(before, _l.shellRemovedNamed(before[index].label));
  }

  /// Puts removed rings back in their old order, next to any pinned since.
  void _offerRingUndo(List<_PinnedOuterTransitRing> before, String message) {
    showUndoToast(context, message, () {
      if (!mounted) return;
      final now = {for (final r in _pinnedTransitRings) r.id: r};
      final all = [for (final r in before) now.remove(r.id) ?? r, ...now.values];
      setState(() {
        _pinnedTransitRings
          ..clear()
          ..addAll(all.skip(all.length > 3 ? all.length - 3 : 0));
      });
    });
  }

  void _clearPinnedTransitRings() {
    if (_pinnedTransitRings.isEmpty) return;
    final before = [..._pinnedTransitRings];
    setState(() {
      _pinnedTransitRings.clear();
    });
    _offerRingUndo(before, _l.shellRemoved);
  }

  void _refreshPinnedTransitRings(WindingController w) {
    if (!mounted || _pinnedTransitRings.isEmpty) return;
    setState(() {
      for (var i = 0; i < _pinnedTransitRings.length; i++) {
        final r = _pinnedTransitRings[i];
        _pinnedTransitRings[i] = _evaluatePinnedRingData(
          w: w,
          woundJd: r.jdUt,
          fallbackUtc: r.utcDatetime,
          fallbackPlanets: r.planets,
          color: r.color,
          existingId: r.id,
          existingLabel: r.label,
          savedChartId: r.savedChartId,
          savedCaseId: r.savedCaseId,
        );
      }
    });
  }

  Future<void> _swapBiwheelCharts() async {
    final outer = _biwheelOuterChartArgs;
    final w = _winding;
    if (outer == null || w == null) return;

    final prevInner = _effectiveChartArgsForAction(w)
      ..remove('biwheelOuterChart');
    prevInner['label'] = resolveChartTitle(_caseData, fallback: 'Inner');
    if (w.planets.isNotEmpty) {
      prevInner['planets'] = w.planets;
    }

    final newOuter = prevInner;
    final newInner = Map<String, dynamic>.from(outer);
    final innerCd = newInner['chartData'] is Map
        ? (newInner['chartData'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final newInnerJd = (innerCd['jdUt'] as num?)?.toDouble() ??
        (innerCd['jd_ut'] as num?)?.toDouble() ??
        (newInner['jdUt'] as num?)?.toDouble() ??
        w.currentJd;

    setState(() {
      _caseData = <String, dynamic>{
        ...newInner,
        'biwheelOuterChart': newOuter,
      };
      _biwheelOuterChartArgs = newOuter;
    });

    await w.jumpToJd(newInnerJd);
    _loadComparisonBiwheel();
  }

  void _refreshArabicParts({bool notify = true}) {
    final w = _winding;
    if (w == null || !mounted) return;
    final defs = _effectiveBaseSettings;
    final q = _arabicPartsQuery.trim();
    final cat = _arabicPartsCategory == 'All' ? null : _arabicPartsCategory;
    Map<String, dynamic>? res;
    if (ParabolaBridge.isAvailable) {
      try {
        res = ParabolaBridge().getArabicParts(
          jdUt: w.currentJd,
          lat: w.lat,
          lon: w.lon,
          hsys: w.hsys,
          siderealAyanamsa: w.siderealAyanamsa,
          siderealConfig: w.siderealConfig,
          query: q.isEmpty ? null : q,
          category: cat,
          traditionalOnly: _arabicPartsTraditionalOnly,
          lotPolarityMode: defs.lotPolarityMode,
          bodyIds: w.bodyIds,
          chartOptions: defs.toWire(),
        );
      } catch (_) {}
    }
    res ??= const <String, dynamic>{};
    final parsed = ((res['parts'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();

    List<Map<String, dynamic>> pinnedList = const [];
    if (_pinnedArabicPartIds.isNotEmpty) {
      final byId = {for (final p in parsed) (p['id'] as String? ?? ''): p};
      final missing =
          _pinnedArabicPartIds.where((id) => !byId.containsKey(id)).toList();
      if (missing.isEmpty) {
        pinnedList = _pinnedArabicPartIds
            .map((id) => byId[id])
            .whereType<Map<String, dynamic>>()
            .toList();
      } else {
        Map<String, dynamic>? pinRes;
        if (ParabolaBridge.isAvailable) {
          try {
            pinRes = ParabolaBridge().getArabicParts(
              jdUt: w.currentJd,
              lat: w.lat,
              lon: w.lon,
              hsys: w.hsys,
              siderealAyanamsa: w.siderealAyanamsa,
              siderealConfig: w.siderealConfig,
              lotPolarityMode: defs.lotPolarityMode,
              includeIds: _pinnedArabicPartIds.toList(),
              bodyIds: w.bodyIds,
              chartOptions: defs.toWire(),
            );
          } catch (_) {}
        }
        pinRes ??= const <String, dynamic>{};
        pinnedList = ((pinRes['parts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList();
      }
    }

    void assign() {
      _arabicParts = parsed;
      _pinnedArabicPartOverlays = pinnedList;
      _arabicPartsTotalCatalog =
          (res!['totalCatalogCount'] as num?)?.toInt() ?? parsed.length;
      _arabicPartsEffectiveDay =
          (res['effectiveDayFormula'] as bool?) ?? w.isDayChart;
    }

    if (notify) {
      setState(assign);
    } else {
      assign();
    }
  }

  void _refreshFixedStars({bool notify = true}) {
    final w = _winding;
    if (w == null || !mounted) return;
    final defs = _effectiveBaseSettings;
    Map<String, dynamic>? res;
    if (ParabolaBridge.isAvailable) {
      try {
        res = ParabolaBridge().getFixedStars(
          jdUt: w.currentJd,
          lat: w.lat,
          lon: w.lon,
          hsys: w.hsys,
          siderealAyanamsa: w.siderealAyanamsa,
          siderealConfig: w.siderealConfig,
          catalog: _fixedStarCatalog,
          orbDeg: _fixedStarOrbDeg,
          conjunctionsOnly: _fixedStarConjunctionsOnly,
          pinnedIds: _pinnedFixedStarIds.toList(),
          bodyIds: w.bodyIds,
          chartOptions: defs.toWire(),
        );
      } catch (_) {}
    }
    res ??= const <String, dynamic>{};
    final rawStars = ((res['stars'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();

    void assign() {
      _fixedStars = rawStars;
      _fixedStarsTotalCatalog =
          (res!['totalCatalogCount'] as num?)?.toInt() ?? rawStars.length;
    }

    if (notify) {
      setState(assign);
    } else {
      assign();
    }
  }

  void _toggleArabicPartPin(String id) {
    setState(() {
      if (_pinnedArabicPartIds.contains(id)) {
        _pinnedArabicPartIds = Set<String>.from(_pinnedArabicPartIds)..remove(id);
      } else {
        _pinnedArabicPartIds = Set<String>.from(_pinnedArabicPartIds)..add(id);
        _showArabicPartsOnWheel = true;
      }
    });
    _refreshArabicParts();
  }

  void _toggleFixedStarPin(String id) {
    setState(() {
      if (_pinnedFixedStarIds.contains(id)) {
        _pinnedFixedStarIds = Set<String>.from(_pinnedFixedStarIds)..remove(id);
      } else {
        _pinnedFixedStarIds = Set<String>.from(_pinnedFixedStarIds)..add(id);
        _showFixedStarsOnWheel = true;
      }
    });
    _refreshFixedStars();
  }

  void _refreshAsteroids({bool notify = true}) {
    final w = _winding;
    if (w == null || !mounted) return;
    Map<String, dynamic>? res;
    if (ParabolaBridge.isAvailable) {
      try {
        res = ParabolaBridge().computeAsteroidPositions(
          jdUt: w.currentJd,
          lat: w.lat,
          lon: w.lon,
          hsys: w.hsys,
          siderealAyanamsa: w.siderealAyanamsa,
          tier: _asteroidTier,
          orbDeg: _asteroidOrbDeg,
          conjunctionsOnly: _asteroidConjunctionsOnly,
          pinnedIds: _pinnedAsteroidIds.toList(),
          bodyIds: w.bodyIds,
          siderealConfig: w.siderealConfig,
          chartOptions: w.effectiveChartOptions(),
        );
      } catch (_) {}
    }

    final rawList = ((res?['asteroids'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) {
          final map = Map<String, dynamic>.from(m.cast<String, dynamic>());
          final degInSign = (map['degInSign'] as num?)?.toDouble() ?? 0.0;
          final degInt = (map['deg'] as num?)?.toInt() ?? degInSign.floor();
          final minInt = (map['min'] as num?)?.toInt() ??
              (((degInSign - degInt) * 60.0).floor().clamp(0, 59));
          map.putIfAbsent('deg', () => degInt);
          map.putIfAbsent('min', () => minInt);
          return map;
        })
        .toList();

    final totalCat =
        (res?['totalCatalogCount'] as num?)?.toInt() ?? _asteroidsTotalCatalog;

    void assign() {
      _asteroids = rawList;
      _asteroidsTotalCatalog = totalCat;
      w.asteroids = rawList;
      w.asteroidTotalCount = totalCat;
    }

    if (notify) {
      setState(assign);
    } else {
      assign();
    }
  }

  /// Filters the computed list and, from three letters, looks the query up among every
  /// minor planet the core knows (all 1.6 million when the catalogue is installed).
  void _searchAsteroidCatalog(String q) {
    final shown = {for (final a in _asteroids) (a['bodyId'] as num?)?.toInt()};
    final hits = q.trim().length < 3 || !ParabolaBridge.isAvailable
        ? const <Map<String, dynamic>>[]
        : ParabolaBridge()
            .getAsteroidCatalog(query: q, tier: 'all_300', limit: 20)
            .asteroids
            .where((h) => !shown.contains((h['bodyId'] as num?)?.toInt()))
            .toList();
    setState(() {
      _asteroidsQuery = q;
      _asteroidCatalogHits = hits;
    });
  }

  void _toggleAsteroidPin(int sweId) {
    setState(() {
      if (_pinnedAsteroidIds.contains(sweId)) {
        _pinnedAsteroidIds = Set<int>.from(_pinnedAsteroidIds)..remove(sweId);
      } else {
        _pinnedAsteroidIds = Set<int>.from(_pinnedAsteroidIds)..add(sweId);
        _showAsteroidsOnWheel = true;
      }
    });
    _refreshAsteroids();
  }

  Future<void> _setChartVarga(
    WindingController w,
    String division, {
    VargaConventionsConfig? conventions,
  }) async {
    final norm = normalizeVargaCode(division);
    final convMap = conventions?.toWire() ?? w.vargaConventions;
    await w.setVarga(norm, conventions: convMap);
    if (!mounted) return;
    setState(() {
      if (norm != 'D1' &&
          _effectiveChartStyle == 'western_wheel' &&
          _chartStyleOverride == null) {
        // Keep wheel badge visible; user can switch wheel/North Sq/South Sq freely.
      }
    });
    if (_showAsteroidsOnWheel || _activeTab == 7) {
      _refreshAsteroids(notify: true);
    }
    if (_vargaTransitKey != null || _vargaTransitReport != null) {
      _vargaTransitKey = null;
      _vargaTransitReport = null;
      if (_showTransitsOverlay && norm != 'D1') _loadVargaTransits(w);
    }
  }

  Future<void> _saveVargaAsChart(
    WindingController w,
    String division,
    VargaConventionsConfig conv,
  ) async {
    await _setChartVarga(w, division, conventions: conv);
    if (!mounted) return;
    final cid = _currentCaseId;
    final chId = _currentChartId;
    if (cid != null && chId != null && ParabolaBridge.isAvailable) {
      try {
        ParabolaBridge().setChartVarga(
          caseId: cid,
          chartId: chId,
          vargaDivision: normalizeVargaCode(division),
          vargaConventions: conv.toWire(),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _l.chartVargaSaved('${normalizeVargaCode(division)} ${vargaMetaForCode(division).sanskrit}'),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      } catch (_) {}
    }
    await _openSaveOrAttachSheet(w);
  }

  Future<void> _openVargaAccordion(WindingController w) async {
    await showVargaAccordionPopup(
      context,
      controller: w,
      chartStyle: _effectiveChartStyle,
      vedicLabelStyle: _effectiveVedicLabelStyle,
      showNakshatras: _effectiveShowNakshatras,
      onSettleDivision: (div, conv) async {
        await _setChartVarga(w, div, conventions: conv);
      },
      onSaveDivisionAsChart: (div, conv) async {
        await _saveVargaAsChart(w, div, conv);
      },
    );
  }

  String? _sessionChartKey;

  /// Host: share this chart, then the moment it is wound to. The chart is
  /// shared as opened (not as wound), so guests wind the same chart.
  void _shareToSession() {
    final s = CollabSession.instance, w = _winding, data = _caseData;
    if (!s.isHost || w == null || data == null) return;
    final key = '${identityHashCode(data)}';
    if (key != _sessionChartKey || s.sharedChart == null) {
      _sessionChartKey = key;
      s.shareChart(data, momentJd: w.currentJd);
    } else {
      s.shareMoment(w.currentJd);
    }
  }

  /// Guest: follow the host's moment on the chart they shared.
  void _onSessionChanged() {
    final s = CollabSession.instance, w = _winding;
    if (s.isHost) return _shareToSession();
    if (!s.isGuest || w == null || _caseData?['sessionShared'] != true) return;
    final m = s.sharedMomentJd;
    if (m != null && (m - w.currentJd).abs() > 1e-7 && !w.isDragging) {
      w.jumpToJd(m);
    }
  }

  void _onWindingChanged() {
    _shareToSession();
    final w = _winding;
    if (w != null && !w.isDragging && !_isSettlingRelease) {
      _tickController.forward(from: 0);
    }
    if (mounted) {
      if (_selectedPlanetIndex != null &&
          w != null &&
          _selectedPlanetIndex! >= w.planets.length) {
        _selectedPlanetIndex = null;
      }
      if (_biwheelOuterChartArgs != null &&
          w != null &&
          _comparisonOuterPlanets.isNotEmpty) {
        _comparisonCrossAspects =
            _computeComparisonCrossAspects(w.planets, _comparisonOuterPlanets);
      }
      if (_pinnedTransitRings.isNotEmpty && w != null && !w.isDragging) {
        for (var i = 0; i < _pinnedTransitRings.length; i++) {
          final r = _pinnedTransitRings[i];
          if (r.planets.isNotEmpty && w.planets.isNotEmpty) {
            final refreshedCross =
                _computeComparisonCrossAspects(r.planets, w.planets)
                  ..sort(
                    (a, b) => ((a['orbDeg'] as num?)?.toDouble() ?? 99.0)
                        .compareTo((b['orbDeg'] as num?)?.toDouble() ?? 99.0),
                  );
            _pinnedTransitRings[i] = _PinnedOuterTransitRing(
              id: r.id,
              label: r.label,
              jdUt: r.jdUt,
              utcDatetime: r.utcDatetime,
              chartArgs: r.chartArgs,
              planets: r.planets,
              crossAspects: refreshedCross,
              transitInBaseHouses: r.transitInBaseHouses,
              color: r.color,
              savedChartId: r.savedChartId,
              savedCaseId: r.savedCaseId,
            );
          }
        }
      }
      if (w != null && !w.isDragging) {
        if (_arabicPartsEnabled || _showArabicPartsOnWheel) {
          _refreshArabicParts(notify: false);
        }
        if (_showFixedStarsOnWheel || _activeTab == 5) {
          _refreshFixedStars(notify: false);
        }
        if (_showAsteroidsOnWheel || _activeTab == 7) {
          _refreshAsteroids(notify: false);
        }
        if (_shouldShowBakedDashas(w)) {
          final targetRef = w.isWound ? w.currentJd : (_lastDashaRefJd ?? nowUtcJd());
          final refMoved = _lastDashaRefJd == null ||
              (targetRef - _lastDashaRefJd!).abs() > 0.25;
          final ayaChanged = _lastDashaAyanamsa != w.siderealAyanamsa;
          if (_liveDashaTimeline == null || refMoved || ayaChanged) {
            _refreshChartDasha(w);
          }
        }
      }
      if (widget.tabId != null && w != null && !_applyingSyncedEpoch) {
        final tab = WorkspaceTabManager.instance.tabs
            .where((t) => t.id == widget.tabId)
            .firstOrNull;
        if (tab != null && tab.linkedTime && !w.isDragging) {
          WorkspaceTabManager.instance.broadcastEpoch(
            w.currentJd,
            sourceTabId: widget.tabId,
          );
        }
      }
      if (isCastStage) _followPhoneChart();
      if (w != null && w.isDragging) {
        _dragFrame.value++;
      } else {
        setState(() {});
      }
      if (ParabolaFeatureGates.castingEnabled &&
          (w == null ||
              !w.isDragging ||
              CastSessionService.instance.isCasting)) {
        _syncCastStage();
      }
    }
  }

  @override
  void dispose() {
    CastStageHost.chart.removeListener(_followPhoneChart);
    CollabSession.instance.removeListener(_onSessionChanged);
    hideBodyTooltip();
    WorkspaceTabManager.instance.epochBus
        .removeListener(_onWorkspaceEpochSignal);
    _timeline?.removeListener(_onTimelineChanged);
    _timeline?.dispose();
    _winding?.removeListener(_onWindingChanged);
    _winding?.dispose();
    _tickController.dispose();
    _dragVisualController.dispose();
    _dragFrame.dispose();
    super.dispose();
  }

  // ── Geometry & Continuous Watch-Hand Dragging ───────────────────────────────

  double get _ascLon {
    final w = _winding;
    if (w == null) return 0.0;
    if (w.cusps.length > 1) return w.asc;
    return 0.0;
  }

  double _currentDisplayedWheelAnchor(WindingController w) {
    final defs = _effectiveBaseSettings;
    final ascDeg = (w.hasHouses && w.cusps.length > 1) ? w.asc : 0.0;
    final mcDeg =
        (w.hasHouses && w.cusps.length > 10) ? w.mc : (ascDeg + 270.0) % 360.0;
    final restAnchor = resolveWheelAnchorLon(
      orientation: defs.wheelOrientation,
      ascLon: ascDeg,
      mcLon: mcDeg,
      hasHouses: w.hasHouses && w.cusps.length > 1,
    );
    if (_frozenWheelAnchorLon != null) {
      return _frozenWheelAnchorLon!;
    }
    if (_isSettlingRelease) {
      final tSettle = Curves.easeInOutCubic.transform(
        1.0 - _dragVisualController.value,
      );
      return lerpAngleDeg(_settleStartAnchorLon, restAnchor, tSettle);
    }
    return restAnchor;
  }

  double _screenPosToLon(Offset localPos, double radius, double anchorLon) {
    final defs = _effectiveBaseSettings;
    return wheelScreenPosToLon(
      localPos,
      radius,
      anchorLon: anchorLon,
      baseScreenDeg: resolveWheelBaseScreenDeg(
        defs.wheelOrientation,
        defs.wheelRotationOffsetDeg,
      ),
      clockwise: defs.wheelDirection == 'clockwise',
    );
  }

  void _onPlanetDragStart(int planetIndex, DragStartDetails details) {
    final w = _winding;
    if (w == null || planetIndex >= w.planets.length) return;

    final anchor = _currentDisplayedWheelAnchor(w);
    final box = _wheelKey.currentContext?.findRenderObject() as RenderBox?;

    double? startPointerLon;
    if (box != null) {
      final localPos = box.globalToLocal(details.globalPosition);
      final radius = box.size.width / 2;
      final dx = localPos.dx - radius;
      final dy = localPos.dy - radius;
      if (dx * dx + dy * dy >= 14.0 * 14.0) {
        startPointerLon = _screenPosToLon(localPos, radius, anchor);
      }
    } else {
      startPointerLon = (w.planets[planetIndex]['lon'] as num).toDouble();
    }

    setState(() {
      _frozenWheelAnchorLon = anchor;
      _isSettlingRelease = false;
      _draggingPlanetIndex = planetIndex;
      _prevPointerLon = startPointerLon;
      _unwrappedDragDeltaDeg = 0.0;
    });
    _degreeTicks.reset();

    if (AppThemeController.instance.reduceMotionActive) {
      _dragVisualController.value = 1.0;
    } else {
      _dragVisualController.forward();
    }

    w.beginDrag(planetIndex);
  }

  void _onPlanetDragUpdate(DragUpdateDetails details) {
    final w = _winding;
    if (_draggingPlanetIndex == null || w == null) return;
    final box = _wheelKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final localPos = box.globalToLocal(details.globalPosition);
    final radius = box.size.width / 2;
    final dx = localPos.dx - radius;
    final dy = localPos.dy - radius;
    if (dx * dx + dy * dy < 14.0 * 14.0) return;

    final anchor = _frozenWheelAnchorLon ?? _currentDisplayedWheelAnchor(w);
    final pointerLon = _screenPosToLon(localPos, radius, anchor);

    if (_prevPointerLon == null) {
      _prevPointerLon = pointerLon;
      return;
    }

    final delta = signedAngleDiffDeg(_prevPointerLon!, pointerLon);
    _prevPointerLon = pointerLon;
    _unwrappedDragDeltaDeg += delta;
    _scheduleDragFlush();
  }

  void _scheduleDragFlush() {
    // Touch screens deliver 120-240 pointer events per second; winding once per
    // frame with the latest angle keeps every frame to a single chart solve.
    if (_dragFlushScheduled) return;
    _dragFlushScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) => _flushPlanetDrag());
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  bool _dragFlushScheduled = false;

  // During a planet drag only the wheel and the live readouts change, so they
  // listen to this tick instead of the whole screen rebuilding (and re-laying
  // out and re-describing for accessibility) every frame. Release rebuilds all.
  final ValueNotifier<int> _dragFrame = ValueNotifier<int>(0);

  Widget _live(Widget Function() build) =>
      ListenableBuilder(listenable: _dragFrame, builder: (_, __) => build());

  void _flushPlanetDrag() {
    if (!_dragFlushScheduled) return;
    _dragFlushScheduled = false;
    final w = _winding;
    if (_draggingPlanetIndex == null || w == null) return;
    w.updateDragDelta(_unwrappedDragDeltaDeg);
    final target = w.dragPlanetLon;
    if (target != null && _degreeTicks.update(target)) {
      _tickDegreeHaptic();
    }
  }

  /// A light tick as the dragged body crosses a whole degree. Phones and
  /// tablets buzz; desktop and web have no haptic engine, so they stay silent.
  void _tickDegreeHaptic() {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    HapticFeedback.selectionClick();
  }

  /// Two fingers turning the wheel carry the Moon with them, along the same path
  /// as dragging it: a quarter turn is about a week.
  void _onWheelTwistStart() {
    final w = _winding;
    if (w == null || w.isDragging) return;
    final moon = w.planets.indexWhere((p) => (p['id'] as num?)?.toInt() == 1);
    if (moon >= 0) _onPlanetDragStart(moon, DragStartDetails());
  }

  void _onWheelTwistUpdate(double clockwiseRad) {
    if (_draggingPlanetIndex == null) return;
    final deg = clockwiseRad * 180.0 / math.pi;
    _unwrappedDragDeltaDeg =
        _effectiveBaseSettings.wheelDirection == 'clockwise' ? deg : -deg;
    _scheduleDragFlush();
  }

  void _onWheelTwistEnd() => _onPlanetDragEnd(DragEndDetails());

  void _onPlanetDragEnd(DragEndDetails details) {
    if (!mounted) return;
    _flushPlanetDrag(); // land exactly where the finger was released
    final w = _winding;
    if (w == null && _draggingPlanetIndex == null) return;
    final currentAnchor = _frozenWheelAnchorLon ??
        (w != null ? _currentDisplayedWheelAnchor(w) : 0.0);

    setState(() {
      _settleStartAnchorLon = currentAnchor;
      _draggingPlanetIndex = null;
      _frozenWheelAnchorLon = null;
      _prevPointerLon = null;
      _isSettlingRelease =
          !AppThemeController.instance.reduceMotionActive;
    });

    w?.commitDrag();
    _syncCastStage();

    if (AppThemeController.instance.reduceMotionActive) {
      _dragVisualController.value = 0.0;
    } else {
      _dragVisualController.reverse();
    }
  }

  void _onPlanetDragCancel() {
    final wasActive =
        _draggingPlanetIndex != null || (_winding?.isDragging ?? false);
    _draggingPlanetIndex = null;
    _frozenWheelAnchorLon = null;
    _prevPointerLon = null;
    if (!mounted || !wasActive) return;
    final w = _winding;
    if (w == null) return;
    final currentAnchor = _currentDisplayedWheelAnchor(w);

    setState(() {
      _settleStartAnchorLon = currentAnchor;
      _isSettlingRelease =
          !AppThemeController.instance.reduceMotionActive;
    });

    w.cancelDrag();

    if (AppThemeController.instance.reduceMotionActive) {
      _dragVisualController.value = 0.0;
    } else {
      _dragVisualController.reverse();
    }
  }

  void _openSpokenChartBriefing() {
    final w = _winding;
    if (w == null) return;
    final title = resolveChartTitle(_caseData, fallback: 'Natal Chart');
    final a11y = AppThemeController.instance.accessibility;
    Map<String, dynamic>? narration;
    if (ParabolaBridge.isAvailable && w.hasHouses && w.windowHours <= 0.01) {
      try {
        narration = ParabolaBridge().narrateChart(
          jdUt: w.currentJd,
          lat: w.lat,
          lon: w.lon,
          hsys: w.hsys,
          chartTitle: title,
          verbosity: a11y.verbosity,
          clockFace: a11y.clockFaceWheelNavigation,
          siderealAyanamsa: w.siderealAyanamsa,
          siderealConfig: w.siderealConfig,
        );
      } catch (_) {}
    }
    narration ??= synthesizeDartChartNarration(
      chartTitle: title,
      utcDatetime: w.displayMoment,
      zodiacMode: w.zodiacMode,
      hsys: w.hsys,
      hasHouses: w.hasHouses,
      asc: w.asc,
      mc: w.mc,
      dsc: w.dsc,
      ic: w.ic,
      planets: w.planets,
      cusps: w.cusps,
      aspects: w.aspects,
      lots: w.lots,
    );
    showAccessibleChartBriefingSheet(context, narration: narration);
  }

  void _openSettingsSheet() {
    final w = _winding;
    if (w == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          AppTheme.isLiquidGlass ? Colors.transparent : AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (sheetContext) => _glassSheet(
        _ChartSettingsSheet(
        catalog: _catalog,
        siderealCatalog: _siderealCatalog,
        currentJdUt: w.currentJd,
        currentHsys: w.hsys,
        currentAyanamsa: w.siderealAyanamsa,
        currentSiderealConfig: w.siderealConfig,
        currentBodyIds: w.bodyIds,
        currentVargaDivision: w.vargaDivision,
        onVargaChanged: (div) => _setChartVarga(w, div),
        onOpenVargaAccordion: () => _openVargaAccordion(w),
        showAsteroidsOnWheel: _showAsteroidsOnWheel,
        asteroidTier: _asteroidTier,
        asteroidOrbDeg: _asteroidOrbDeg,
        onAsteroidSettingsChanged: (showOnWheel, tier, orbDeg) {
          setState(() {
            _showAsteroidsOnWheel = showOnWheel;
            _asteroidTier = tier;
            _asteroidOrbDeg = orbDeg;
          });
          if (_showAsteroidsOnWheel || _activeTab == 7) {
            _refreshAsteroids();
          }
        },
        onApply: (hsys, ayanamsa, siderealConfig, bodyIds) {
          w.updateSettings(
            hsys: hsys,
            siderealAyanamsa: ayanamsa,
            clearAyanamsa: ayanamsa == null && siderealConfig == null,
            siderealConfig: siderealConfig,
            clearSiderealConfig: siderealConfig == null,
            bodyIds: bodyIds,
          );
          _refreshPinnedTransitRings(w);
        },
      ),
      ),
    );
  }

  String _houseSystemLabel(String code) {
    final list = (_catalog?['houseSystems'] as List?) ?? const [];
    for (final item in list) {
      if (item['code'] == code) return item['label'] as String;
    }
    return DefaultChartSettingsConfig.houseSystemLabel(code);
  }

  /// Wraps a modal sheet body in liquid glass when that theme is active.
  Widget _glassSheet(Widget child) {
    if (!AppTheme.isLiquidGlass) return child;
    return LiquidGlassSurface(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
      blurSigma: 20,
      refraction: 14,
      band: 18,
      specular: 0.5,
      tint: AppTheme.surface,
      tintAmount: 0.30,
      shadow: AppTheme.shadowRaised,
      child: child,
    );
  }

  // What the wheel area last drew, so print shows the same thing.
  ChartWheelPainter Function()? _wheelForPrint;
  VedicSquareChart Function()? _squareForPrint;
  List<Map<String, dynamic>> _printOuter = const [], _printCross = const [];

  void _printChart() => showPrintSheet(context, _chartPrintJob);

  Future<PrintJob?> _chartPrintJob(AppLocalizations l) async {
    final w = _winding;
    if (w == null || w.planets.isEmpty) return null;
    final title = resolveChartTitle(_caseData, fallback: l.printSecChart);
    final moment = formatChartMoment(w.currentJd,
        lat: w.lat, lon: w.lon, hasLocation: w.hasLocation, weekday: false);
    final place = '${_caseData?['location'] ?? ''}'.trim();
    final record = _savedChartRecord;
    final caseId = _currentCaseId;
    final outer = _printOuter, cross = _printCross;
    final outerName = '${_biwheelOuterChartArgs?['label'] ?? l.caseCreateRoleTransit}';
    final photo = record == null || caseId == null ? null : await loadChartPhoto(caseId, record);
    // On a wound chart the wheel is no longer the birth moment; say which it is.
    final birth = record != null && record['isLocked'] != true
        ? birthFacts(l, record)
        : [
            (l.printDate, moment),
            if (place.isNotEmpty) (l.printPlace, place),
          ];
    final caption = [
      if (record != null && w.isWound) moment,
      if (w.vargaDivision != 'D1') w.vargaDivision,
      w.zodiacMode,
      _houseSystemLabel(w.hsys),
      if (outer.isNotEmpty) l.printBiwheelCaption(outerName),
    ].where((x) => x.isNotEmpty).join(' · ');
    final square = _squareForPrint, wheel = _wheelForPrint;
    final chart = <String, dynamic>{
      'planets': w.planets,
      'cusps': w.cusps,
      'lots': w.lots,
      'aspects': w.aspects,
      'midpoints': w.midpoints,
      'asc': w.asc,
      'mc': w.mc,
      'vertex': w.vertex,
      'isDayChart': w.isDayChart,
      'lat': w.lat,
      'armc': w.armc,
    };
    final figure = square != null
        ? await widgetFigure(square(), label: l.printWheelLabel, caption: caption)
        : wheel != null
            ? wheelFigure(painter: wheel, label: l.printWheelLabel, caption: caption)
            : analysisWheel(l, chart, hasHouses: w.hasHouses, caption: caption);
    return PrintJob(
      title: title,
      subtitle: [moment, place].where((x) => x.isNotEmpty).join(' · '),
      sections: [
        PrintSection(l.printSecBirth, birthBlocks(l, birth, photo: photo, name: title)),
        PrintSection(l.printSecChart, [figure]),
        if (outer.isNotEmpty)
          PrintSection(outerName, [
            PrintHeading(outerName),
            positionsTable(l, outer, houses: false),
            if (cross.isNotEmpty) aspectsTable(l, cross),
          ]),
        ...chartDataSections(l, chart, hasHouses: w.hasHouses),
        if (_showArabicPartsOnWheel && _pinnedArabicPartOverlays.isNotEmpty)
          PrintSection(l.printArabicParts, [
            PrintHeading(l.printArabicParts),
            positionsTable(l, _pinnedArabicPartOverlays, houses: false),
          ]),
        if (_showFixedStarsOnWheel && _fixedStars.isNotEmpty)
          PrintSection(l.printFixedStars, [
            PrintHeading(l.printFixedStars),
            PrintTable([l.setLinkTokenNameLabel, l.printColPosition], [
              for (final st in _fixedStars)
                ['${st['name'] ?? ''}', formatSignDms((st['lon'] as num?)?.toDouble() ?? 0)],
            ]),
          ]),
        if (_showAsteroidsOnWheel && _asteroids.isNotEmpty)
          PrintSection(l.printAsteroids, [PrintHeading(l.printAsteroids), positionsTable(l, _asteroids, houses: false)]),
      ],
    );
  }

  void _openChartExportSheet(WindingController w) {
    final chartTitle = resolveChartTitle(_caseData, fallback: 'Chart');
    showExportAndSendSheet(
      context,
      printJob: _chartPrintJob,
      artifactKind: 'chart',
      title: chartTitle,
      caseId: _currentCaseId,
      itemId: _currentChartId,
      jdUt: w.currentJd,
      lat: w.lat,
      lon: w.lon,
      hsys: w.hsys,
      siderealAyanamsa: w.siderealAyanamsa,
      vargaDivision: w.vargaDivision,
      chartInput: {
        'label': chartTitle,
        'role': 'natal',
        'year': 2000,
        'month': 1,
        'day': 1,
        'timeType': 'EXACT',
        'jdUtOverride': w.currentJd,
        'lat': w.lat,
        'lon': w.lon,
        'hsys': w.hsys,
        if (w.siderealAyanamsa != null)
          'siderealAyanamsa': w.siderealAyanamsa,
        if (_caseData?['location'] != null)
          'locationName': _caseData!['location'],
      },
    );
  }

  Widget _barIconBtn({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color? color,
  }) =>
      IconButton(
        key: key,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.padded,
          minimumSize: Size.square(AppDensity.hit(context)),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(icon, color: color ?? AppTheme.secondary, size: 18),
        tooltip: tooltip,
        onPressed: onPressed,
      );

  Future<void> _openDashaView(
    WindingController w, {
    Map<String, dynamic>? baseArgs,
  }) =>
      Navigator.pushNamed(
        context,
        '/dasha_view',
        arguments: {
          ...(baseArgs ?? _natalNavArgs()),
          'jdUt': w.natalJd,
          'referenceJdUt': w.isWound ? w.currentJd : nowUtcJd(),
        },
      );

  Future<void> _openTimelineScrubber(
    WindingController w, {
    required Map<String, dynamic> arguments,
  }) async {
    // A typed route, not pushNamed<double>: the shell's onGenerateRoute builds
    // MaterialPageRoute<dynamic>, which cannot be cast to Route<double?> and
    // threw as soon as the scrubber opened.
    final pickedJd = await Navigator.push<double>(
      context,
      MaterialPageRoute<double>(
        settings: RouteSettings(name: '/timeline', arguments: arguments),
        builder: (_) => const TimeScrubberScreen(),
      ),
    );
    if (pickedJd != null && mounted) {
      // Winding a saved chart is a clear request to see transits, so open the
      // outer wheel and park the scrubber on the picked moment straight away;
      // the heavier chart refresh can finish behind it.
      _revealTransitsForMoment(pickedJd);
      await w.jumpToJd(pickedJd);
    }
  }

  List<Widget> _buildAppBarActions(WindingController? w) {
    final l10n = l10nOf(context);
    final themeCtrl = AppThemeController.instance;
    final canPopOut = ParabolaPlatformService.instance.supportsMultiWindow &&
        themeCtrl.multiWindowEnabled;
    final chartTitle = resolveChartTitle(_caseData, fallback: _l.chartFallbackChart);
    final isCompactBar = MediaQuery.sizeOf(context).width < 540;
    return [
          const LanguageQuickToggleButton(),
          if (w != null && w.isWound)
            _barIconBtn(
              key: const Key('chart_appbar_revert_start_btn'),
              icon: PIcons.restore_rounded,
              color: AppTheme.primary,
              tooltip: l10n.chartRevertToStart,
              onPressed: () => _revertToStartingEpoch(w),
            ),
          if (w != null)
            _barIconBtn(
              key: const Key('chart_edit_btn'),
              icon: PIcons.edit_outlined,
              tooltip: l10n.chartEditTooltip,
              onPressed: () => _editCurrentChart(w),
            ),
          if (w != null && (!isCompactBar || CollabSession.instance.active))
            _barIconBtn(
              key: const Key('chart_session_btn'),
              icon: PIcons.people_outline_rounded,
              color: CollabSession.instance.active ? AppTheme.primary : null,
              tooltip: _l.sessTitle,
              onPressed: () => showCollabSessionSheet(context),
            ),
          if (w != null && MediaQuery.sizeOf(context).width >= 600)
            _barIconBtn(
              key: const Key('chart_print_btn'),
              icon: PIcons.print_rounded,
              tooltip: l10n.printAction,
              onPressed: _printChart,
            ),
          if (canPopOut && w != null)
            _barIconBtn(
              key: const Key('chart_popout_window_btn'),
              icon: PIcons.open_in_new_rounded,
              tooltip: _l.chartOpenDesktopWindow,
              onPressed: () {
                ParabolaPlatformService.instance.openNewDesktopWindow(
                  route: '/chart_view',
                  title: chartTitle,
                  args: _effectiveChartArgsForAction(w),
                  caseId: _currentCaseId,
                  chartId: _currentChartId,
                );
              },
            ),
          _barIconBtn(
            key: const Key('chart_a11y_briefing_btn'),
            icon: PIcons.record_voice_over_rounded,
            tooltip: _l.chartSpokenBriefingTooltip,
            onPressed: _openSpokenChartBriefing,
          ),
          // Under 400 dp the bar can't take another icon; Cast moves into
          // the techniques menu there.
          if (ParabolaFeatureGates.castingEnabled &&
              AppThemeController.instance.workspacePreferences.showCastIcon &&
              MediaQuery.sizeOf(context).width >= 400)
            _barIconBtn(
              key: const Key('chart_cast_btn'),
              icon: PIcons.cast_rounded,
              tooltip: _l.chartCastTooltip,
              onPressed: () {
                _syncCastStage();
                showCastConnectSheet(context);
              },
            ),
          if (w?.isLoading == true)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(AppTheme.secondary)),
                ),
              ),
            ),
          PopupMenuButton<String>(
            key: const Key('chart_techniques_menu_btn'),
            tooltip: _l.chartTechniquesTooltip,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            color: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppTheme.border),
            ),
            onSelected: (value) async {
              if (w == null) return;
              final baseArgs = <String, dynamic>{
                'jdUt': w.currentJd,
                'lat': w.lat,
                'lon': w.lon,
                'hasLocation': w.hasLocation,
                'hsys': w.hsys,
                if (_currentCaseId != null) 'caseId': _currentCaseId,
                if (_currentChartId != null) 'chartId': _currentChartId,
                if (_currentCaseTitle != null) 'caseTitle': _currentCaseTitle,
                if (_caseData?['location'] != null)
                  'location': _caseData!['location'],
                if (w.siderealAyanamsa != null)
                  'siderealAyanamsa': w.siderealAyanamsa,
                if (w.siderealConfig != null)
                  'siderealConfig': w.siderealConfig,
              };
              switch (value) {
                case 'cast':
                  _syncCastStage();
                  await showCastConnectSheet(context);
                  break;
                case 'progressions':
                  _openProgressions();
                  break;
                case 'print':
                  _printChart();
                  break;
                case 'zr':
                  await Navigator.pushNamed(context, '/zr_view',
                      arguments: baseArgs);
                  break;
                case 'dashas':
                  await _openDashaView(w, baseArgs: baseArgs);
                  break;
                case 'acg':
                  await Navigator.pushNamed(context, '/acg_view',
                      arguments: baseArgs);
                  break;
                case 'lunations':
                  await Navigator.pushNamed(context, '/lunations_view',
                      arguments: baseArgs);
                  break;
                case 'planetarium':
                  await Navigator.pushNamed(
                    context,
                    '/planetarium',
                    arguments: {
                      ...baseArgs,
                      'label': (_caseData?['name'] as String?) ?? 'Chart Sky',
                    },
                  );
                  break;
                case 'patterns':
                  await Navigator.pushNamed(context, '/pattern_search',
                      arguments: baseArgs);
                  break;
                case 'transit_calendar':
                  if (_currentCaseId == null || _currentChartId == null) break;
                  await showTransitCalendarSheet(
                    context,
                    caseId: _currentCaseId!,
                    chartId: _currentChartId!,
                    chartName: _currentCaseTitle ?? '',
                    natalJd: w.natalJd,
                    lat: w.hasLocation ? w.lat : null,
                    lon: w.hasLocation ? w.lon : null,
                    hsys: w.hsys,
                  );
                  break;
                case 'timeline':
                  await _openTimelineScrubber(
                    w,
                    arguments: {
                      ...baseArgs,
                      'returnJdOnApply': true,
                    },
                  );
                  break;
                case 'sidereal':
                  await Navigator.pushNamed(context, '/sidereal_observatory');
                  break;
                case 'year_ephemeris':
                  await Navigator.pushNamed(
                    context,
                    '/year_ephemeris',
                    arguments: {
                      ...baseArgs,
                      'year': jdToUtcDateTime(w.currentJd).year,
                    },
                  );
                  break;
                case 'export_send':
                  _openChartExportSheet(w);
                  break;
                case 'human_design':
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => HumanDesignScreen(
                        jdUt: w.currentJd,
                        name: (_caseData?['name'] as String?) ?? 'Chart',
                      ),
                    ),
                  );
                  break;
              }
            },
            itemBuilder: (context) => [
              if (ParabolaFeatureGates.castingEnabled &&
                  AppThemeController.instance.workspacePreferences.showCastIcon &&
                  MediaQuery.sizeOf(context).width < 400)
                themedMenuItem(
                  key: const Key('chart_tech_cast'),
                  value: 'cast',
                  icon: PIcons.cast_rounded,
                  iconColor: AppTheme.secondary,
                  label: _l.chartCastTooltip,
                ),
              themedMenuItem(
                key: const Key('chart_tech_progressions'),
                value: 'progressions',
                icon: PIcons.trending_up_rounded,
                iconColor: AppTheme.primary,
                label: _l.progTitle,
              ),
              themedMenuItem(
                key: const Key('chart_tech_zr'),
                value: 'zr',
                icon: PIcons.timelapse_rounded,
                iconColor: AppTheme.primary,
                label: _l.chartTechZr,
              ),
              themedMenuItem(
                key: const Key('chart_tech_dashas'),
                value: 'dashas',
                icon: PIcons.auto_graph_rounded,
                iconColor: AppTheme.gold,
                label: _l.chartTechDashas,
              ),
              themedMenuItem(
                key: const Key('chart_tech_acg'),
                value: 'acg',
                icon: PIcons.public_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartTechAcg,
              ),
              themedMenuItem(
                key: const Key('chart_tech_lunations'),
                value: 'lunations',
                icon: PIcons.brightness_3_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartTechLunations,
              ),
              themedMenuItem(
                key: const Key('chart_tech_planetarium'),
                value: 'planetarium',
                icon: PIcons.travel_explore_rounded,
                iconColor: AppTheme.primary,
                label: _l.chartTechPlanetarium,
              ),
              themedMenuItem(
                key: const Key('chart_tech_patterns'),
                value: 'patterns',
                icon: PIcons.manage_search_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartTechPatterns,
              ),
              themedMenuItem(
                key: const Key('chart_tech_timeline'),
                value: 'timeline',
                icon: PIcons.linear_scale_rounded,
                iconColor: AppTheme.primary,
                label: _l.chartTechTimeline,
              ),
              if (_currentCaseId != null && _currentChartId != null)
                themedMenuItem(
                  key: const Key('chart_tech_transit_calendar'),
                  value: 'transit_calendar',
                  icon: PIcons.event_available_rounded,
                  iconColor: AppTheme.primary,
                  label: l10nOf(context).calTransitsMenu,
                ),
              const PopupMenuDivider(),
              themedMenuItem(
                key: const Key('chart_tech_sidereal'),
                value: 'sidereal',
                icon: PIcons.auto_awesome_rounded,
                iconColor: AppTheme.textMuted,
                label: _l.chartTechSidereal,
              ),
              themedMenuItem(
                key: const Key('chart_tech_year'),
                value: 'year_ephemeris',
                icon: PIcons.calendar_month_outlined,
                iconColor: AppTheme.textMuted,
                label: _l.chartTechYearEphemeris,
              ),
              themedMenuItem(
                key: const Key('chart_tech_print'),
                value: 'print',
                icon: PIcons.print_rounded,
                iconColor: AppTheme.secondary,
                label: _l.printAction,
              ),
              themedMenuItem(
                key: const Key('chart_tech_export_send'),
                value: 'export_send',
                icon: PIcons.ios_share_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartTechExport,
              ),
              if (AppThemeController.instance
                  .isExperimentUnlocked('human_design'))
                themedMenuItem(
                  key: const Key('chart_tech_human_design'),
                  value: 'human_design',
                  icon: PIcons.hub_rounded,
                  iconColor: AppTheme.textMuted,
                  label: _l.chartTechHumanDesign,
                ),
            ],
            child: Semantics(button: true, child: Container(
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.symmetric(
                horizontal: isCompactBar ? 6 : 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                gradient: AppTheme.cardGradient,
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isCompactBar)
                    Icon(
                      PIcons.auto_awesome_mosaic_rounded,
                      size: 18,
                      color: AppTheme.secondary,
                    )
                  else
                    Text(
                      _l.chartTechniquesShort,
                      style: AppText.micro(context).copyWith(
                        color: AppTheme.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  const SizedBox(width: 2),
                  Icon(PIcons.keyboard_arrow_down_rounded,
                      size: 15, color: AppTheme.secondary),
                ],
              ),
            )),
          ),
          PopupMenuButton<String>(
            key: const Key('chart_more_menu_btn'),
            tooltip: _l.chartMoreMenuTooltip,
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.padded,
              minimumSize: Size.square(AppDensity.hit(context)),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(PIcons.more_horiz_rounded,
                color: AppTheme.secondary, size: 19),
            color: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppTheme.border),
            ),
            onSelected: (value) {
              switch (value) {
                case 'wallpaper':
                  showChartWallpaperSheet(context);
                  break;
                case 'lenses':
                  showTraditionLensesSheet(context);
                  break;
                case 'contribute':
                  showKnowledgeEntryEditorSheet(context);
                  break;
                case 'lots':
                  setState(() => _showLots = !_showLots);
                  break;
                case 'arabic_parts':
                  setState(() {
                    _arabicPartsEnabled = !_arabicPartsEnabled;
                    if (_arabicPartsEnabled) {
                      _activeTab = 2;
                    } else {
                      _showArabicPartsOnWheel = false;
                    }
                  });
                  if (_arabicPartsEnabled) {
                    _refreshArabicParts();
                  }
                  break;
                case 'fixed_stars':
                  setState(() {
                    _showFixedStarsOnWheel = !_showFixedStarsOnWheel;
                    if (_showFixedStarsOnWheel) {
                      _activeTab = 5;
                    }
                  });
                  if (_showFixedStarsOnWheel || _activeTab == 5) {
                    _refreshFixedStars();
                  }
                  break;
                case 'asteroids':
                  setState(() {
                    _showAsteroidsOnWheel = !_showAsteroidsOnWheel;
                    if (_showAsteroidsOnWheel) {
                      _activeTab = 7;
                    }
                  });
                  if (_showAsteroidsOnWheel || _activeTab == 7) {
                    _refreshAsteroids();
                  }
                  break;
                case 'aspects':
                  setState(() => _showAspects = !_showAspects);
                  break;
                case 'midpoints':
                  setState(
                      () => _showMidpointsOnWheel = !_showMidpointsOnWheel);
                  break;
                case 'transits':
                  _setShowTransitsOverlay(!_showTransitsOverlay);
                  break;
                case 'add_wound_outer_ring':
                  if (w != null && w.isWound) {
                    _addWoundChartAsOuterTransitRing(w);
                  }
                  break;
                case 'save_wound_chart':
                  if (w != null && w.isWound) {
                    _deriveChartFromMoment(
                      w,
                      jdUt: w.currentJd,
                      label:
                          '${resolveChartTitle(_caseData, fallback: "Chart")} (Wound)',
                      sourceFormat: 'parabola_derived_wound',
                    );
                  }
                  break;
                case 'qr':
                  _shareChartViaQr();
                  break;
                case 'settings':
                  _openSettingsSheet();
                  break;
                case 'duplicate_tab':
                  if (w != null) {
                    WorkspaceTabManager.instance.openTab(
                      route: '/chart_view',
                      kind: _biwheelOuterChartArgs != null ? 'biwheel' : 'chart',
                      title: chartTitle,
                      args: _effectiveChartArgsForAction(w),
                      forceNew: true,
                      activate: true,
                    );
                  }
                  break;
                case 'chart_defaults':
                  Navigator.pushNamed(context, '/chart_defaults').then((_) {
                    if (!mounted) return;
                    if (_hasReceivedSettings && !_preferUserDefaults) return;
                    setState(() {
                      _applySettingsProfile(_effectiveBaseSettings);
                    });
                  });
                  break;
                case 'client_alerts':
                  _openChartAlertsAndContactDialog();
                  break;
                case 'photo':
                  _openChartPhotoActions();
                  break;
                case 'save_as_case':
                  _saveAsCase();
                  break;
              }
            },
            itemBuilder: (context) => [
              if (_currentCaseId == null && _caseData?['saveAsCaseInput'] is Map)
                themedMenuItem(
                  key: const Key('chart_menu_save_as_case'),
                  value: 'save_as_case',
                  icon: PIcons.bookmark_add_outlined,
                  iconColor: AppTheme.gold,
                  label: _l.chartMenuSaveAsCase,
                ),
              themedMenuItem(
                key: const Key('chart_menu_wallpaper'),
                value: 'wallpaper',
                icon: PIcons.wallpaper_rounded,
                iconColor: AppTheme.primary,
                label: _l.chartMenuWallpaper,
              ),
              themedMenuItem(
                key: const Key('chart_menu_lenses'),
                value: 'lenses',
                icon: PIcons.filter_alt_outlined,
                iconColor: AppTheme.secondary,
                label: _l.kbTraditionLensesTitle,
              ),
              themedMenuItem(
                key: const Key('chart_menu_contribute'),
                value: 'contribute',
                icon: PIcons.edit_note_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartMenuContributeKb,
              ),
              const PopupMenuDivider(),
              themedMenuItem(
                key: const Key('chart_menu_lots'),
                value: 'lots',
                icon: _showLots
                    ? PIcons.brightness_7
                    : PIcons.brightness_7_outlined,
                iconColor: _showLots ? AppTheme.gold : AppTheme.textMuted,
                label: _showLots
                    ? _l.chartMenuHideLots
                    : _l.chartMenuShowLots,
              ),
              themedMenuItem(
                key: const Key('chart_menu_arabic_parts'),
                value: 'arabic_parts',
                icon: _arabicPartsEnabled
                    ? PIcons.diamond_rounded
                    : PIcons.diamond_outlined,
                iconColor:
                    _arabicPartsEnabled ? AppTheme.gold : AppTheme.textMuted,
                label: _arabicPartsEnabled
                    ? _l.chartMenuHideArabicParts
                    : _l.chartMenuShowArabicParts,
              ),
              themedMenuItem(
                key: const Key('chart_menu_fixed_stars'),
                value: 'fixed_stars',
                icon: _showFixedStarsOnWheel
                    ? PIcons.auto_awesome_rounded
                    : PIcons.auto_awesome_outlined,
                iconColor:
                    _showFixedStarsOnWheel ? AppTheme.gold : AppTheme.textMuted,
                label: _showFixedStarsOnWheel
                    ? _l.chartMenuHideFixedStars
                    : _l.chartMenuShowFixedStars,
              ),
              themedMenuItem(
                key: const Key('chart_menu_asteroids'),
                value: 'asteroids',
                icon: _showAsteroidsOnWheel
                    ? PIcons.scatter_plot_rounded
                    : PIcons.scatter_plot_outlined,
                iconColor: _showAsteroidsOnWheel
                    ? AppTheme.secondary
                    : AppTheme.textMuted,
                label: _showAsteroidsOnWheel
                    ? l10nOf(context).chartMenuAsteroidsHide
                    : l10nOf(context).chartMenuAsteroidsShow,
              ),
              themedMenuItem(
                key: const Key('chart_menu_midpoints'),
                value: 'midpoints',
                icon: PIcons.adjust_rounded,
                iconColor: _showMidpointsOnWheel
                    ? AppTheme.secondary
                    : AppTheme.textMuted,
                label: _showMidpointsOnWheel
                    ? _l.chartMenuHideMidpoints
                    : _l.chartMenuShowMidpoints,
              ),
              themedMenuItem(
                key: const Key('chart_menu_aspects'),
                value: 'aspects',
                icon: _showAspects ? PIcons.hub_rounded : PIcons.hub_outlined,
                iconColor:
                    _showAspects ? AppTheme.secondary : AppTheme.textMuted,
                label: _showAspects ? _l.chartMenuHideAspectLines : _l.chartMenuShowAspectLines,
              ),
              if (_canToggleTransits && _biwheelOuterChartArgs == null)
                themedMenuItem(
                  key: const Key('chart_menu_transits'),
                  value: 'transits',
                  icon: _showTransitsOverlay
                      ? PIcons.track_changes_rounded
                      : PIcons.visibility_outlined,
                  iconColor: _showTransitsOverlay
                      ? AppTheme.secondary
                      : AppTheme.textMuted,
                  label:
                      _showTransitsOverlay ? _l.chartHideTransits : _l.chartShowTransits,
                ),
              if (w != null && w.isWound) ...[
                themedMenuItem(
                  key: const Key('chart_menu_add_wound_outer_ring'),
                  value: 'add_wound_outer_ring',
                  icon: PIcons.donut_large_rounded,
                  iconColor: AppTheme.secondary,
                  label: _l.chartMenuAddWoundRing,
                ),
                themedMenuItem(
                  key: const Key('chart_menu_save_wound_chart'),
                  value: 'save_wound_chart',
                  icon: PIcons.bookmark_add_rounded,
                  iconColor: AppTheme.gold,
                  label: _l.chartMenuSaveWound,
                ),
              ],
              if (AppThemeController.instance.workspacePreferences.showShareIcon)
                themedMenuItem(
                  key: const Key('chart_menu_qr'),
                  value: 'qr',
                  icon: PIcons.qr_code_2_rounded,
                  iconColor: AppTheme.text,
                  label: _l.chartMenuShareQr,
                ),
              themedMenuItem(
                key: const Key('chart_menu_settings'),
                value: 'settings',
                icon: PIcons.tune_rounded,
                iconColor: AppTheme.text,
                label: _l.chartMenuHouseZodiac,
              ),
              if (themeCtrl.multiTabEnabled && w != null)
                themedMenuItem(
                  key: const Key('chart_menu_duplicate_tab'),
                  value: 'duplicate_tab',
                  icon: PIcons.tab_rounded,
                  iconColor: AppTheme.primary,
                  label: _l.chartMenuOpenNewTab,
                ),
              themedMenuItem(
                key: const Key('chart_menu_chart_defaults'),
                value: 'chart_defaults',
                icon: PIcons.settings_suggest_rounded,
                iconColor: AppTheme.secondary,
                label: _l.chartMenuDefaultSettings,
              ),
              if (_currentCaseId != null && _currentChartId != null)
                themedMenuItem(
                  key: const Key('chart_menu_photo'),
                  value: 'photo',
                  icon: PIcons.photo_camera_outlined,
                  iconColor: AppTheme.primary,
                  label: ChartPhotoRef.of(_savedChartRecord) == null
                      ? _l.photoAdd
                      : _l.photoChange,
                ),
              if (_currentCaseId != null && _currentChartId != null)
                themedMenuItem(
                  key: const Key('chart_menu_client_alerts'),
                  value: 'client_alerts',
                  icon: PIcons.notifications_active_outlined,
                  iconColor: AppTheme.gold,
                  label: _l.chartMenuAlertsRole,
                ),
            ],
          ),
        ];
  }

  Widget _buildEmbeddedUtilityStrip(WindingController w) {
    final parts = chartMomentParts(
      w.currentJd,
      lat: w.lat,
      lon: w.lon,
      hasLocation: w.hasLocation,
      context: context,
    );
    final loc = ((_caseData?['location'] as String?) ?? '').trim();
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.9),
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          if (ChartPhotoRef.of(_savedChartRecord) != null) ...[
            _headerAvatar(excludeSemantics: false),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              label:
                  '${parts.dateLabel}, ${parts.yearLabel}, ${parts.timeLabel}${loc.isNotEmpty ? ', $loc' : ''}',
              excludeSemantics: true,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${parts.dateLabel}, ${parts.yearLabel} · ${parts.timeLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.micro(context).copyWith(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (loc.isNotEmpty)
                    Text(
                      loc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.micro(context).copyWith(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
            ),
          ),
          ..._buildAppBarActions(w),
        ],
      ),
    );
  }

  AppLocalizations get _l => l10nOf(context);

  @override
  void deactivate() {
    if (chartMenuHandlers.value == _chartShortcuts) chartMenuHandlers.value = null;
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    if (CastSessionService.instance.isLive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncStageFollow());
    }
    if (chartMenuHandlers.value != _chartShortcuts) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) chartMenuHandlers.value = _chartShortcuts;
      });
    }
    return KeymapScope(
        autofocus: true,
        handlers: _chartShortcuts(),
        child: PrintScope(job: _chartPrintJob, child: _buildScreen(context)),
      );
  }

  // ── Keyboard: select, wind, step and toggle without a pointer ──────────

  int? _keySelectIndex(int delta) {
    final n = _winding?.planets.length ?? 0;
    if (n == 0) return null;
    final cur = _selectedPlanetIndex;
    return cur == null ? (delta > 0 ? 0 : n - 1) : (cur + delta) % n;
  }

  void _keySelect(int? i) {
    final w = _winding;
    if (w == null || i == null || i < 0 || i >= w.planets.length) return;
    setState(() => _selectedPlanetIndex = i);
    announceForAccessibility(
      context,
      formatSpokenPlanet(w.planets[i],
          ascAnchorLon: _ascLon,
          includeClock: AppThemeController.instance.accessibility.clockFaceWheelNavigation),
    );
  }

  void _openBodyCard(int i, {Rect? anchor}) {
    final w = _winding;
    if (w == null || i >= w.planets.length) return;
    setState(() => _selectedPlanetIndex = i);
    final box = context.findRenderObject() as RenderBox?;
    final c = box == null ? Offset.zero : box.localToGlobal(box.size.center(Offset.zero));
    final name = '${w.planets[i]['name']}';
    SuggestionService.instance.focus(SuggestionService.bodyNode(name));
    showBodyTooltip(
      context,
      BodyTooltipData.fromPlanet(_inspectorPlanet(w, w.planets[i]),
          aspects: w.aspects,
          hasHouses: w.hasHouses,
          karaka: w.karakaRolesFor(_effectiveBaseSettings.karakaEight)[name]),
      anchor: anchor ?? Rect.fromCenter(center: c, width: 2, height: 2),
      aspectLinesShown: !_hiddenAspectBodies.contains(name),
      // With every aspect line off, a switch for one body would do nothing.
      onAspectLinesChanged: !_showAspects
          ? null
          : (shown) {
              if (!mounted) return;
              setState(() => _hiddenAspectBodies = shown
                  ? ({..._hiddenAspectBodies}..remove(name))
                  : {..._hiddenAspectBodies, name});
            },
    );
  }

  /// Winds time until the selected body (planet, asteroid or point) has moved
  /// [deg] along the zodiac, as dragging it would.
  Future<void> _keyWind(double deg) async {
    final w = _winding;
    final i = _selectedPlanetIndex;
    if (w == null || w.planets.isEmpty) return;
    if (i == null) return _keySelect(0);
    if (i >= w.planets.length || w.isDragging) return;
    w.beginDrag(i);
    w.updateDragDelta(deg);
    await w.commitDrag();
    _syncCastStage();
    if (!mounted || i >= w.planets.length) return;
    final p = w.planets[i];
    announceForAccessibility(
        context,
        p['constellation'] is Map
            ? formatSpokenPlanet(p, includeClock: false)
            : '${localizeAstroName(_l, '${p['name']}')} ${formatSignDms((p['lon'] as num).toDouble(), includeSeconds: false)}');
  }

  void _semanticWind(int i, double deg) {
    setState(() => _selectedPlanetIndex = i);
    _keyWind(deg);
  }

  /// To just past the next (or just before the previous) sign boundary.
  Future<void> _keyWindSign(int dir) async {
    final w = _winding;
    final i = _selectedPlanetIndex;
    if (w == null || i == null || i >= w.planets.length) return _keyWind(0);
    final lon = ((w.planets[i]['lon'] as num).toDouble() % 360 + 360) % 360;
    final target = dir > 0 ? (lon / 30).floor() * 30 + 30.05 : (lon / 30).ceil() * 30 - 30.05;
    await _keyWind(target - lon);
  }

  Future<void> _keyStep(double factor) async {
    final w = _winding;
    if (w == null) return;
    final days = _stepOptions[_selectedStep].days * factor.abs();
    if (factor > 0) {
      await w.stepForward(days: days);
    } else {
      await w.stepBack(days: days);
    }
    _syncCastStage();
  }

  void _keyToggle(String what, bool Function() flip) {
    final on = flip();
    announceForAccessibility(context, on ? _l.chartToggleShown(what) : _l.chartToggleHidden(what));
  }

  Map<String, VoidCallback> _chartShortcuts() {
    final selected = _selectedPlanetIndex;
    return {
      'chart.next_body': () => _keySelect(_keySelectIndex(1)),
      'chart.prev_body': () => _keySelect(_keySelectIndex(-1)),
      for (var n = 1; n <= 10; n++) 'chart.body_$n': () => _keySelect(n - 1),
      // Escape deselects first; with nothing selected it goes back as usual.
      if (selected != null) 'chart.deselect': () {
        hideBodyTooltip();
        setState(() => _selectedPlanetIndex = null);
      },
      'chart.body_info': () {
        if (selected != null) _openBodyCard(selected);
      },
      'chart.wind_forward': () => _keyWind(1),
      'chart.wind_back': () => _keyWind(-1),
      'chart.wind_forward_big': () => _keyWind(10),
      'chart.wind_back_big': () => _keyWind(-10),
      'chart.wind_forward_fine': () => _keyWind(0.1),
      'chart.wind_back_fine': () => _keyWind(-0.1),
      'chart.wind_forward_sign': () => _keyWindSign(1),
      'chart.wind_back_sign': () => _keyWindSign(-1),
      'chart.step_forward': () => _keyStep(1),
      'chart.step_back': () => _keyStep(-1),
      'chart.step_forward_big': () => _keyStep(10),
      'chart.step_back_big': () => _keyStep(-10),
      'chart.now': () async {
        await _winding?.jumpToJd(nowUtcJd());
        _syncCastStage();
        if (mounted) announceForAccessibility(context, _l.chartAnnounceNow);
      },
      'chart.toggle_aspects': () => _keyToggle(_l.inspectorAspectsHeading, () {
            setState(() => _showAspects = !_showAspects);
            return _showAspects;
          }),
      'chart.toggle_lots': () => _keyToggle(_l.chartToggleLots, () {
            setState(() => _showLots = !_showLots);
            return _showLots;
          }),
      'chart.toggle_asteroids': () => _keyToggle(_l.chartToggleAsteroids, () {
            setState(() => _showAsteroidsOnWheel = !_showAsteroidsOnWheel);
            if (_showAsteroidsOnWheel) _refreshAsteroids();
            return _showAsteroidsOnWheel;
          }),
      'chart.toggle_stars': () => _keyToggle(_l.chartToggleFixedStars, () {
            setState(() => _showFixedStarsOnWheel = !_showFixedStarsOnWheel);
            if (_showFixedStarsOnWheel) _refreshFixedStars();
            return _showFixedStarsOnWheel;
          }),
      'chart.toggle_midpoints': () => _keyToggle(_l.chartToggleMidpoints, () {
            setState(() => _showMidpointsOnWheel = !_showMidpointsOnWheel);
            return _showMidpointsOnWheel;
          }),
      'chart.read_aloud': _openSpokenChartBriefing,
    };
  }

  Widget _buildScreen(BuildContext context) {
    final w = _winding;
    final label = resolveChartTitle(_caseData, fallback: 'Natal Chart');
    final screenWidth = MediaQuery.of(context).size.width;
    final size = math.min(screenWidth - 32.0, 420.0);

    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final chartGlass = AppThemeController.instance.chartAppearance;
        return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: widget.embeddedInTabHost
          ? null
          : AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (ChartPhotoRef.of(_savedChartRecord) != null) ...[
                        _headerAvatar(excludeSemantics: true),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if ((_caseData?['subjectDesignation'] as String?) ==
                          'client') ...[
                        const SizedBox(width: 8),
                        Container(
                          key: const Key('chart_view_client_badge'),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.gold.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _l.chartClientBadge,
                            style: TextStyle(
                              color: AppTheme.gold,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              actions: _buildAppBarActions(w),
            ),
      body: ChartWallpaperBackdrop(
        appearance: chartGlass,
        child: w == null
            ? const Center(child: CircularProgressIndicator.adaptive())
            : Column(
                children: [
                  if (widget.embeddedInTabHost) _buildEmbeddedUtilityStrip(w),
                  const SuggestionSpot(),
                  Expanded(child: _buildBody(w, size)),
                ],
              ),
      ),
      bottomNavigationBar:
          (w == null || (_isNatalTransitContext && !_showTransitsOverlay))
              ? null
              : _buildEmbeddedTimelineDock(w),
    );
      },
    );
  }

  Widget _buildUncertaintyBanner(WindingController w) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(PIcons.blur_on_rounded, color: AppTheme.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  w.hasHouses
                      ? _l.chartUncertaintyWindow(formatDecimal(w.windowHours / 2, 1))
                      : _l.chartHouselessWindow(formatDecimal(w.windowHours / 2, 1)),
                  style: TextStyle(
                    color: AppTheme.warning,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                if (w.uncertaintyNote.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    w.uncertaintyNote,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonBiwheelBanner(WindingController w) {
    final innerTitle = resolveChartTitle(_caseData, fallback: _l.chartFallbackInner);
    final outerTitle = resolveChartTitle(_biwheelOuterChartArgs, fallback: _l.chartRingOuter);
    return Container(
      key: const Key('chart_biwheel_comparison_banner'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(PIcons.donut_large_rounded, size: 15, color: AppTheme.secondary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _l.chartBiwheelBanner(innerTitle, outerTitle),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton.icon(
            key: const Key('chart_biwheel_swap_btn'),
            onPressed: _swapBiwheelCharts,
            style: TextButton.styleFrom(
              visualDensity: AppDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            ),
            icon: const Icon(PIcons.swap_horiz_rounded, size: 15),
            label: Text(_l.chartSwap, style: const TextStyle(fontSize: 11)),
          ),
          TextButton(
            key: const Key('chart_biwheel_clear_btn'),
            onPressed: () {
              setState(() {
                _biwheelOuterChartArgs = null;
                _comparisonOuterPlanets = const [];
                _comparisonCrossAspects = const [];
                _caseData?.remove('biwheelOuterChart');
              });
            },
            style: TextButton.styleFrom(
              visualDensity: AppDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            ),
            child: Text(_l.actionClear,
                style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
          ),
        ],
      ),
    );
  }

  Widget _buildPinnedTransitRingsBanner(
    WindingController w, {
    String? liveTransitUtc,
  }) {
    final innerTitle = resolveChartTitle(_caseData, fallback: _l.chartFallbackNatal);
    final newest = _pinnedTransitRings.last;
    return Container(
      key: const Key('chart_pinned_transit_rings_banner'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(PIcons.donut_large_rounded,
                  size: 15, color: AppTheme.secondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _pinnedTransitRings.length == 1
                      ? _l.chartOuterRingBanner(innerTitle, newest.utcDatetime)
                      : _l.chartOuterRingsBanner(_pinnedTransitRings.length, innerTitle),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (_pinnedTransitRings.length > 1)
                ButtonInkWell(
                  key: const Key('chart_pinned_rings_clear_btn'),
                  onTap: _clearPinnedTransitRings,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      _l.chartClearAll,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _pinnedTransitRings.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Builder(
              builder: (_) {
                final ring = _pinnedTransitRings[i];
                final isOutermost = i == _pinnedTransitRings.length - 1;
                final roleTag = _pinnedTransitRings.length == 1
                    ? _l.chartRingOuter
                    : (isOutermost ? _l.chartRingOuter : _l.chartRingN(i + 1));
                return Row(
                  key: Key('chart_pinned_ring_row_$i'),
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: ring.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '$roleTag • ${ring.utcDatetime}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ButtonInkWell(
                      key: Key('chart_pinned_ring_save_btn_$i'),
                      onTap: ring.isSaved
                          ? null
                          : () => _savePinnedTransitRing(w, i),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: (ring.isSaved
                                  ? AppTheme.success
                                  : AppTheme.gold)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: (ring.isSaved
                                    ? AppTheme.success
                                    : AppTheme.gold)
                                .withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              ring.isSaved
                                  ? PIcons.check_rounded
                                  : PIcons.bookmark_add_outlined,
                              size: 11,
                              color: ring.isSaved
                                  ? AppTheme.success
                                  : AppTheme.gold,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              ring.isSaved ? _l.chartSaved : _l.actionSave,
                              style: TextStyle(
                                color: ring.isSaved
                                    ? AppTheme.success
                                    : AppTheme.gold,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: _l.chartRingOpenTooltip,
                      child: ButtonInkWell(
                        key: Key('chart_pinned_ring_open_btn_$i'),
                        onTap: () => _openPinnedTransitRingInTab(w, i),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            PIcons.open_in_new_rounded,
                            size: 14,
                            color: AppTheme.secondary,
                          ),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: _l.chartRingRemoveTooltip,
                      child: ButtonInkWell(
                        key: Key('chart_pinned_ring_remove_btn_$i'),
                        onTap: () => _removePinnedTransitRing(i),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            PIcons.close_rounded,
                            size: 14,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          if (liveTransitUtc != null && liveTransitUtc.isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(PIcons.track_changes_rounded,
                    size: 12, color: AppTheme.primary),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    _l.chartLiveTransitsRing(liveTransitUtc),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ButtonInkWell(
                  key: const Key('chart_pinned_hide_live_transits_btn'),
                  onTap: () => _setShowTransitsOverlay(false),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Text(
                      _l.chartHideLive,
                      style: TextStyle(
                        color: AppTheme.primaryText,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWheelView(WindingController w, double wheelSize) {
    if (_effectiveChartStyle == 'actual_sky') {
      return _buildActualSkyView(w, wheelSize);
    }
    final tlFrame = _timeline?.currentFrame;
    final hasStaticBiwheel =
        _biwheelOuterChartArgs != null && _comparisonOuterPlanets.isNotEmpty;
    final hasPinnedRings = !hasStaticBiwheel && _pinnedTransitRings.isNotEmpty;
    final showScrubBiwheel = !hasStaticBiwheel &&
        _showTransitsOverlay &&
        _biwheelScrubMode &&
        !w.isDragging &&
        !_isSettlingRelease &&
        tlFrame != null &&
        tlFrame.planets.isNotEmpty;

    final List<ChartWheelRing> extraRings;
    List<Map<String, dynamic>> outerPlanets;
    List<Map<String, dynamic>> crossAspects;

    if (hasStaticBiwheel) {
      extraRings = const [];
      outerPlanets = _comparisonOuterPlanets;
      crossAspects = _comparisonCrossAspects;
    } else if (hasPinnedRings) {
      final priorPinned = <ChartWheelRing>[
        for (var i = 0; i < _pinnedTransitRings.length - 1; i++)
          ChartWheelRing(
            label: _pinnedTransitRings[i].utcDatetime,
            planets: _pinnedTransitRings[i].planets,
            color: _pinnedTransitRings[i].color,
          ),
      ];
      if (showScrubBiwheel && priorPinned.length < 3) {
        priorPinned.add(
          ChartWheelRing(
            label: _l.chartRingLive(formatChartMoment(tlFrame.jdUt, lat: w.lat, lon: w.lon, hasLocation: w.hasLocation)),
            planets: tlFrame.planets,
            color: AppTheme.primary,
          ),
        );
      }
      extraRings = priorPinned;
      outerPlanets = _pinnedTransitRings.last.planets;
      crossAspects = _pinnedTransitRings.last.crossAspects;
    } else if (showScrubBiwheel) {
      extraRings = const [];
      outerPlanets = tlFrame.planets;
      crossAspects = w.isWound
          ? (_computeComparisonCrossAspects(tlFrame.planets, w.planets)
            ..sort(
              (a, b) => ((a['orbDeg'] as num?)?.toDouble() ?? 99.0)
                  .compareTo((b['orbDeg'] as num?)?.toDouble() ?? 99.0),
            ))
          : tlFrame.crossAspects;
    } else {
      extraRings = const [];
      outerPlanets = const [];
      crossAspects = const [];
    }

    // In a divisional chart the outer transit ring carries each body's varga
    // longitude (and therefore its house from the varga lagna), not its D1
    // position. Conjunctions to the varga lagna / its lord are flagged on the
    // entries so the readout can highlight them.
    if (w.vargaDivision != 'D1' &&
        !hasStaticBiwheel &&
        _showTransitsOverlay &&
        _vargaTransitReport != null) {
      final transits = (_vargaTransitReport!['bodies'] as List?)
              ?.whereType<Map<String, dynamic>>() ??
          const <Map<String, dynamic>>[];
      if (transits.isNotEmpty) {
        outerPlanets = [
          for (final b in transits)
            {
              'name': b['bodyName'],
              'glyph': bodyGlyph('${b['bodyName']}'),
              'lon': (b['vargaLongitude'] as num).toDouble(),
              'id': b['bodyId'],
              'vargaHouse': b['vargaHouse'],
              'conjunctVargaLagna': b['conjunctVargaLagna'] == true,
              'conjunctVargaLagnaLord': b['conjunctVargaLagnaLord'] == true,
            },
        ];
        crossAspects = const [];
      }
    }

    final effectiveStyle = _effectiveChartStyle;
    final effectiveVedicLabelStyle = _effectiveVedicLabelStyle;
    final effectiveShowNakshatras = _effectiveShowNakshatras;
    final effectiveNakshatraOffset = _effectiveNakshatraOffset(w);
    final mansionStarts = _mansionStartsFor(w);
    final skyRing = _skyRing;
    final hoverTooltipsEnabled =
        AppThemeController.instance.accessibility.chartHoverTooltips;
    _ensureMasterOfNativityLoaded(w);
    final masterPlanetName = _masterOfNativityPlanetName(w);
    final tradLensActive = AppThemeController.instance.isTraditionalLensActive;
    if (effectiveStyle == 'vedic_north' || effectiveStyle == 'vedic_south') {
      final chartGlass = AppThemeController.instance.chartAppearance;
      final effectiveWheelGlass =
          chartGlass.wheelFrostedGlass || AppTheme.isGlassTheme;
      final effectiveDasha = _liveDashaTimeline ?? w.dashaSummary;
      VedicSquareChart square({bool forPrint = false}) => VedicSquareChart(
        style: effectiveStyle,
        planetLabelStyle: effectiveVedicLabelStyle,
        showNakshatras: effectiveShowNakshatras,
        nakshatraOffsetDeg: effectiveNakshatraOffset,
        planets: w.planets,
        outerPlanets: outerPlanets,
        ascLon: w.asc,
        hasHouses: w.hasHouses,
        selectedPlanetIndex: forPrint ? null : _selectedPlanetIndex,
        onPlanetSelected: (i) => setState(
          () => _selectedPlanetIndex = (_selectedPlanetIndex == i ? null : i),
        ),
        chartTitle: resolveChartTitle(
          _caseData,
          fallback: w.vargaDivision == 'D1'
              ? 'Rashi D-1'
              : '${w.vargaDivision} ${vargaMetaForCode(w.vargaDivision).sanskrit}',
        ),
        ayanamsaLabel: w.zodiacMode,
        dashaSummary: effectiveDasha,
        transparentBackground: !forPrint && effectiveWheelGlass,
        masterOfNativityPlanetName: masterPlanetName,
        vargaDivision: w.vargaDivision,
        asteroids: _asteroids,
        showAsteroids: _showAsteroidsOnWheel,
      );
      _squareForPrint = () => square(forPrint: true);
      _wheelForPrint = null;
      _printOuter = outerPlanets;
      _printCross = crossAspects;
      final sq = square();
      return FrostedWheelFrame(
        enabled: effectiveWheelGlass,
        blurSigma: chartGlass.wheelBlurSigma,
        wheelSize: wheelSize,
        isSquare: true,
        child: SizedBox(
          width: wheelSize,
          height: wheelSize,
          child: sq,
        ),
      );
    }

    final wheelAnim = AnimatedBuilder(
      animation: Listenable.merge([_tickAnim, _dragVisualController]),
      builder: (context, _) {
        final dragAmt = _isSettlingRelease
            ? (1.0 -
                Curves.easeInOutCubic.transform(
                  1.0 - _dragVisualController.value,
                ))
            : Curves.easeOutCubic.transform(_dragVisualController.value);
        final houseOpacity = (1.0 - dragAmt).clamp(0.0, 1.0);
        final spreadFactor = (1.0 - dragAmt).clamp(0.0, 1.0);
        final watchHandOpacity = dragAmt.clamp(0.0, 1.0);
        final wheelAnchorLon = _currentDisplayedWheelAnchor(w);
        final scale = (w.isDragging || _isSettlingRelease)
            ? 1.0
            : (1.0 + 0.01 * math.sin(_tickAnim.value * math.pi));

        final chartGlass = AppThemeController.instance.chartAppearance;
        final chartDefs = _effectiveBaseSettings;
        final effectiveWheelGlass =
            chartGlass.wheelFrostedGlass || AppTheme.isGlassTheme;
        final effectiveWheelOpacity =
            effectiveWheelGlass ? chartGlass.wheelGlassOpacity : 1.0;
        return Transform.scale(
          scale: scale,
          child: FrostedWheelFrame(
            enabled: effectiveWheelGlass,
            blurSigma: chartGlass.wheelBlurSigma,
            wheelSize: wheelSize,
            borderColor: AppTheme.border,
            child: SizedBox(
              key: _wheelKey,
              width: wheelSize,
              height: wheelSize,
              child: Builder(
                builder: (wheelCtx) {
                  final baseScreenDeg = resolveWheelBaseScreenDeg(
                    chartDefs.wheelOrientation,
                    chartDefs.wheelRotationOffsetDeg,
                  );
                  final isClockwise = chartDefs.wheelDirection == 'clockwise';
                  ChartWheelPainter wheelPainter({bool forPrint = false}) =>
                      ChartWheelPainter(
                        w.planets,
                        w.cusps,
                        lots: w.lots,
                        aspects: w.aspects,
                        extraRings: extraRings,
                        outerPlanets: outerPlanets,
                        crossAspects: crossAspects,
                        ascOverride: w.cusps.length > 1 ? w.asc : null,
                        mcOverride: w.cusps.length > 1 ? w.mc : null,
                        vertexDeg: w.cusps.length > 1 ? w.vertex : null,
                        wheelAnchorLon: wheelAnchorLon,
                        houseOpacity: houseOpacity,
                        spreadFactor: spreadFactor,
                        watchHandOpacity: watchHandOpacity,
                        draggingPlanetIndex: forPrint ? null : _draggingPlanetIndex,
                        drawInnerPlanetGlyphs: forPrint,
                        showAspects: _showAspects,
                        hiddenAspectBodies: _hiddenAspectBodies,
                        showLots: _showLots,
                        showDegreeIndicators:
                            chartDefs.showDegreeIndicatorsDefault,
                        selectedPlanetIndex: forPrint ? null : _selectedPlanetIndex,
                        backgroundOpacity: forPrint ? 1 : effectiveWheelOpacity,
                        wheelOrientation: chartDefs.wheelOrientation,
                        wheelRotationOffsetDeg:
                            chartDefs.wheelRotationOffsetDeg,
                        clockwise: isClockwise,
                        zodiacRingStyle: _ringStyle,
                        showNakshatras: effectiveShowNakshatras,
                        nakshatraOffsetDeg: effectiveNakshatraOffset,
                        mansionStarts: mansionStarts,
                        constellations: skyRing,
                        degreeLabelPrecision:
                            chartDefs.degreeLabelPrecision,
                        planetGlyphSpreadDeg:
                            chartDefs.planetGlyphSpreadDeg,
                        showRetrogradeBadge:
                            chartDefs.showRetrogradeBadge,
                        showOobBadge: chartDefs.showOobBadge,
                        karakaRoles: chartDefs.showKarakaBadges
                            ? w.karakaRolesFor(chartDefs.karakaEight)
                            : const {},
                        arabicParts: _pinnedArabicPartOverlays,
                        showArabicPartsOnWheel: _showArabicPartsOnWheel &&
                            _pinnedArabicPartOverlays.isNotEmpty,
                        fixedStars: _fixedStars,
                        showFixedStarsOnWheel: _showFixedStarsOnWheel,
                        asteroids: _asteroids,
                        showAsteroidsOnWheel: _showAsteroidsOnWheel,
                        midpoints: w.midpoints,
                        showMidpointsOnWheel: _showMidpointsOnWheel,
                        vargaDivision: w.vargaDivision,
                        masterOfNativityPlanetName: masterPlanetName,
                        traditionalLensActive: tradLensActive,
                        glyphStyle: AppThemeController
                            .instance.chartAppearance.glyphs,
                        chartLat: w.lat,
                        chartArmc: w.armc,
                        chartObliquity: w.trueObliquityDeg,
                        isDayChart: w.isDayChart,
                      );
                  _wheelForPrint = () => wheelPainter(forPrint: true);
                  _squareForPrint = null;
                  _printOuter = outerPlanets;
                  _printCross = crossAspects;
                  ChartWheelRingHit? hitAt(Offset localPos) =>
                      hitTestChartWheelRing(
                        localPos: localPos,
                        wheelSize: wheelSize,
                        cuspsCount: w.cusps.length,
                        hasOuter: outerPlanets.isNotEmpty,
                        extraRingCount: extraRings.length,
                        anchorLon: wheelAnchorLon,
                        baseScreenDeg: baseScreenDeg,
                        clockwise: isClockwise,
                        zodiacRingStyle: _ringStyle,
                        showNakshatras: effectiveShowNakshatras,
                        nakshatraOffsetDeg: effectiveNakshatraOffset,
                        mansionStarts: mansionStarts,
                        constellations: skyRing,
                      );
                  return Directionality(
                    textDirection: TextDirection.ltr,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        MouseRegion(
                          cursor: hoverTooltipsEnabled &&
                                  _hoveredWheelHit != null
                              ? SystemMouseCursors.click
                              : MouseCursor.defer,
                          onHover: (evt) {
                            if (!hoverTooltipsEnabled) {
                              if (_hoveredWheelHit != null) {
                                setState(() => _hoveredWheelHit = null);
                              }
                              return;
                            }
                            final hit = hitAt(evt.localPosition);
                            if (hit != _hoveredWheelHit) {
                              setState(() => _hoveredWheelHit = hit);
                            }
                          },
                          onExit: (_) {
                            if (hoverTooltipsEnabled && _hoveredWheelHit != null) {
                              setState(() => _hoveredWheelHit = null);
                            }
                          },
                          child: GestureDetector(
                            key: const Key('chart_wheel_ring_hit_area'),
                            behavior: HitTestBehavior.translucent,
                            // A screen-reader double-tap lands mid-wheel and hits
                            // nothing; signs are reached through each body instead.
                            excludeFromSemantics: true,
                            onTapUp: (details) {
                              if (!hoverTooltipsEnabled) return;
                              final hit = hitAt(details.localPosition);
                              if (hit == null) return;
                              switch (hit.kind) {
                                case ChartWheelRingHitKind.constellation:
                                  // Touch has no hover: the same line, on and off.
                                  setState(() => _hoveredWheelHit =
                                      _hoveredWheelHit == hit ? null : hit);
                                case ChartWheelRingHitKind.sign:
                                  showSignTooltipPopover(
                                    wheelCtx,
                                    hit.signIndex,
                                  );
                                case ChartWheelRingHitKind.decan:
                                  showDecanTooltipPopover(
                                    wheelCtx,
                                    hit.signIndex,
                                    hit.decan1to3,
                                  );
                                case ChartWheelRingHitKind.nakshatra:
                                  showNakshatraTooltipPopover(
                                    wheelCtx,
                                    hit.nakshatraIndex,
                                    pada: hit.pada1to4,
                                  );
                                case ChartWheelRingHitKind.mansion:
                                  showMansionTooltipPopover(
                                    wheelCtx,
                                    hit.mansionIndex,
                                    starts: mansionStarts!,
                                  );
                              }
                            },
                            child: CustomPaint(
                              size: Size(wheelSize, wheelSize),
                              painter: wheelPainter(),
                            ),
                          ),
                        ),
                        ..._buildPlanetGlyphs(
                          w.planets,
                          wheelSize,
                          cuspsCount: w.cusps.length,
                          hasOuter: outerPlanets.isNotEmpty,
                          extraRingCount: extraRings.length,
                          wheelAnchorLon: wheelAnchorLon,
                          spreadFactor: spreadFactor,
                          showNakshatras: effectiveShowNakshatras,
                          showMansions: mansionStarts != null,
                          masterOfNativityPlanetName: masterPlanetName,
                          showMasterCrown: _shouldShowMasterOfNativity(w),
                        ),
                      _live(
                        () => _buildWindTargetIndicator(
                          w,
                          wheelSize,
                          wheelAnchorLon: wheelAnchorLon,
                          baseScreenDeg: baseScreenDeg,
                          clockwise: isClockwise,
                          cuspsCount: w.cusps.length,
                          hasOuter: outerPlanets.isNotEmpty,
                          extraRingCount: extraRings.length,
                          zodiacRingStyle: _ringStyle,
                          showNakshatras: effectiveShowNakshatras,
                          showMansions: mansionStarts != null,
                        ),
                      ),
                      if (hoverTooltipsEnabled && _hoveredWheelHit != null)
                        Positioned(
                          bottom: 6,
                          left: 8,
                          right: 8,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                key: const Key('wheel_ring_hover_tooltip'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surface
                                      .withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppTheme.secondary
                                        .withValues(alpha: 0.55),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.28),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: Builder(
                                  builder: (_) {
                                    final h = _hoveredWheelHit!;
                                    final text = switch (h.kind) {
                                      ChartWheelRingHitKind.constellation =>
                                        '${h.constellation!.name} · ${h.constellation!.start.toStringAsFixed(1)}°–${h.constellation!.end.toStringAsFixed(1)}°',
                                      ChartWheelRingHitKind.sign =>
                                        signHoverSummary(h.signIndex),
                                      ChartWheelRingHitKind.decan =>
                                        decanHoverSummary(
                                          h.signIndex,
                                          h.decan1to3,
                                        ),
                                      ChartWheelRingHitKind.nakshatra =>
                                        nakshatraHoverSummary(
                                          h.nakshatraIndex,
                                          pada: h.pada1to4,
                                        ),
                                      ChartWheelRingHitKind.mansion =>
                                        mansionHoverSummary(_l, h.mansionIndex),
                                    };
                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (h.kind ==
                                            ChartWheelRingHitKind.nakshatra) ...[
                                          NakshatraPictogramIcon(
                                            index: h.nakshatraIndex,
                                            size: 13,
                                            color: AppTheme.gold,
                                          ),
                                          const SizedBox(width: 5),
                                        ],
                                        Flexible(
                                          child: Text(
                                            text,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: AppTheme.text,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
                },
              ),
            ),
          ),
        );
      },
    );

    return SessionPointers(child: wheelAnim);
  }

  /// Small destination tag during a hand-wind: the exact sign glyph and
  /// degree the dragged body is being brought to. It follows the body around
  /// the wheel, and its position is clamped so it never clips at the edge.
  Widget _buildWindTargetIndicator(
    WindingController w,
    double wheelSize, {
    required double wheelAnchorLon,
    required double baseScreenDeg,
    required bool clockwise,
    required int cuspsCount,
    required bool hasOuter,
    required int extraRingCount,
    required String zodiacRingStyle,
    required bool showNakshatras,
    required bool showMansions,
  }) {
    final target = w.dragPlanetLon;
    if (!w.isDragging || target == null) return const SizedBox.shrink();

    final radius = wheelSize / 2;
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: cuspsCount,
      hasOuter: hasOuter,
      extraRingCount: extraRingCount,
      zodiacRingStyle: zodiacRingStyle,
      showNakshatras: showNakshatras,
      showMansions: showMansions,
    );
    final rad = wheelLonToRad(
      target,
      anchorLon: wheelAnchorLon,
      baseScreenDeg: baseScreenDeg,
      clockwise: clockwise,
    );
    final s = (radius / 160.0).clamp(0.82, 1.75);
    // Sit just inside the dragged glyph so the planet itself stays visible.
    final r = math.max(geom.innerHouse + 12.0, geom.glyphR - 22.0 * s);
    final cx = radius + r * math.cos(rad);
    final cy = radius + r * math.sin(rad);
    final z = lonToZodiacDms(target);
    final deg = '${z.deg}°${z.min.toString().padLeft(2, '0')}′';

    const chipW = 96.0;
    const chipH = 28.0;
    // Guard very small wheels: clamp() throws if its bounds cross.
    final maxLeft = math.max(2.0, wheelSize - chipW - 2);
    final maxTop = math.max(2.0, wheelSize - chipH - 2);
    final left = (cx - chipW / 2).clamp(2.0, maxLeft);
    final top = (cy - chipH / 2).clamp(2.0, maxTop);

    return Positioned(
      key: const ValueKey('wind_target_indicator'),
      left: left,
      top: top,
      width: chipW,
      height: chipH,
      child: IgnorePointer(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: chipW),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppTheme.primary.withValues(alpha: 0.65),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 8,
                ),
              ],
            ),
            // Long sign names or large text scales shrink instead of
            // overflowing the fixed slot.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    kSignGlyphs[z.signIndex],
                    style: TextStyle(
                      fontFamily: 'AstroSymbols',
                      fontSize: 15,
                      color: AppTheme.secondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    deg,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildWheelOverlayBanners(WindingController w) {
    if (_biwheelOuterChartArgs != null) {
      return [
        _buildComparisonBiwheelBanner(w),
        const SizedBox(height: 6),
      ];
    }
    if (_pinnedTransitRings.isNotEmpty) {
      final tlFrame = _timeline?.currentFrame;
      final hasStaticBiwheel =
          _biwheelOuterChartArgs != null && _comparisonOuterPlanets.isNotEmpty;
      final showScrubBiwheel = !hasStaticBiwheel &&
          _showTransitsOverlay &&
          _biwheelScrubMode &&
          !w.isDragging &&
          !_isSettlingRelease &&
          tlFrame != null &&
          tlFrame.planets.isNotEmpty;
      return [
        _buildPinnedTransitRingsBanner(
          w,
          liveTransitUtc: showScrubBiwheel
              ? formatChartMoment(tlFrame.jdUt,
                  lat: w.lat, lon: w.lon, hasLocation: w.hasLocation)
              : null,
        ),
        const SizedBox(height: 6),
      ];
    }
    final vargaBanner = _buildVargaTransitBanner(w);
    return [
      if (vargaBanner != null) ...[vargaBanner, const SizedBox(height: 6)],
    ];
  }

  /// One-line readout of the transits projected onto the displayed varga:
  /// houses from the varga lagna, with conjunctions to the varga lagna or its
  /// lord listed first.
  Widget? _buildVargaTransitBanner(WindingController w) {
    if (w.vargaDivision == 'D1' ||
        !_showTransitsOverlay ||
        _biwheelOuterChartArgs != null ||
        _vargaTransitReport == null) {
      return null;
    }
    final report = _vargaTransitReport!;
    final bodies = (report['bodies'] as List?)
            ?.whereType<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[];
    final lord = (report['vargaLagnaLord'] as String?) ?? '';
    final conjunctions = <String>[];
    final houses = <String>[];
    for (final b in bodies) {
      final name = '${b['bodyName']}';
      final house = _l.alertHouse('${b['vargaHouse']}');
      if (b['conjunctVargaLagna'] == true) {
        conjunctions.add(_l.chartVargaTransitConjunctLagna(name, house));
      } else if (b['conjunctVargaLagnaLord'] == true) {
        conjunctions.add(_l.chartVargaTransitConjunctLord(name, lord, house));
      } else {
        houses.add(_l.chartVargaTransitBody(name, house));
      }
    }
    final summary = [...conjunctions, ...houses].take(3).join(' · ');
    if (summary.isEmpty) return null;
    return Material(
      color: AppTheme.gold.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          _l.chartVargaTransitReadout(
            w.vargaDivision,
            localizeAstroName(_l, '${report['vargaAscSignName']}'),
            summary,
          ),
          style: TextStyle(
            fontSize: 11,
            color: AppTheme.text,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// Progressions and the computation hub, as icons beside the wheel.
  ///
  /// The words are the accessible name and the tooltip (F6, F10). The old
  /// title-and-subtitle cards competed with the chart for the first glance.
  List<Widget> _buildActionNavButtons(WindingController w) => [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _chartIconButton(
              key: const Key('chart_progressions_btn'),
              icon: PIcons.trending_up_rounded,
              label: _l.progTitle,
              onTap: () => _openProgressions(),
            ),
            const SizedBox(width: 8),
            _chartIconButton(
              key: const Key('chart_computation_hub_btn'),
              icon: PIcons.widgets_rounded,
              label: _l.chartHubTitle,
              onTap: () => _openComputationHub(w),
            ),
          ],
        ),
      ];

  Widget _chartIconButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: ButtonInkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Icon(icon, size: 22, color: AppTheme.secondary),
          ),
        ),
      ),
    );
  }

  void _openProgressions() =>
      Navigator.pushNamed(context, '/progressions', arguments: _natalNavArgs());

  Future<void> _openComputationHub(WindingController w) {
    return showComputationHubSheet(
      context,
      chartTitle: resolveChartTitle(_caseData, fallback: _l.chartFallbackChart),
      actions: _hubActions(w),
    );
  }

  List<ComputationHubAction> _hubActions(WindingController w) {
    final prec = (_caseData?['datePrecision'] as String?) ?? '';
    final showYearEphemeris = prec == 'year_only' ||
        (_caseData?['isLiveSky'] != true &&
            _caseData?['month'] == null &&
            !w.hasHouses);
    return [
      ComputationHubAction(
        icon: PIcons.trending_up_rounded,
        title: _l.progTitle,
        subtitle: _l.progCardHint,
        onTap: _openProgressions,
      ),
      ComputationHubAction(
        icon: PIcons.timeline_rounded,
        title: _l.chartTechZr,
        subtitle: _l.chartHubZrSubtitle,
        onTap: () => Navigator.pushNamed(context, '/zr_view',
            arguments: _natalNavArgs()),
      ),
      ComputationHubAction(
        icon: PIcons.account_tree_rounded,
        title: _l.chartHubDashas,
        subtitle: _l.chartHubDashasSubtitle,
        accent: AppTheme.gold,
        onTap: () => _openDashaView(w),
      ),
      if (w.hasLocation)
        ComputationHubAction(
          icon: PIcons.public_rounded,
          title: _l.chartTechAcg,
          subtitle: _l.chartHubAcgSubtitle,
          accent: AppTheme.success,
          onTap: () => Navigator.pushNamed(context, '/acg_view',
              arguments: _natalNavArgs()),
        ),
      ComputationHubAction(
        icon: PIcons.brightness_2_rounded,
        title: _l.chartHubLunations,
        subtitle: _l.chartHubLunationsSubtitle,
        onTap: () => Navigator.pushNamed(context, '/lunations_view',
            arguments: _natalNavArgs()),
      ),
      ComputationHubAction(
        icon: PIcons.auto_awesome_rounded,
        title: _l.chartHubPlanetarium,
        subtitle: _l.chartHubPlanetariumSubtitle,
        onTap: () {
          Navigator.pushNamed(
            context,
            '/planetarium',
            arguments: {
              'jdUt': w.currentJd,
              if (w.hasLocation) 'lat': w.lat,
              if (w.hasLocation) 'lon': w.lon,
              if (_caseData?['location'] is String &&
                  (_caseData!['location'] as String).trim().isNotEmpty)
                'locationName': _caseData!['location'],
              'label': _caseData?['label'] ?? _caseData?['name'] ?? 'Sky',
            },
          );
        },
      ),
      if (showYearEphemeris)
        ComputationHubAction(
          icon: PIcons.calendar_month_rounded,
          title: _l.chartHubYearEphemeris,
          subtitle: _l.chartHubYearEphemerisSubtitle,
          onTap: () {
            final dt = jdToUtcDateTime(w.currentJd);
            Navigator.pushNamed(
              context,
              '/year_ephemeris',
              arguments: {
                'year': (_caseData?['year'] as num?)?.toInt() ?? dt.year,
                if (w.hasLocation) 'lat': w.lat,
                if (w.hasLocation) 'lon': w.lon,
                if (w.siderealAyanamsa != null)
                  'siderealAyanamsa': w.siderealAyanamsa,
                if (w.siderealConfig != null)
                  'siderealConfig': w.siderealConfig,
                if (_caseData?['caseId'] != null)
                  'caseId': _caseData!['caseId'],
                if (_caseData?['caseTitle'] != null)
                  'caseTitle': _caseData!['caseTitle'],
              },
            );
          },
        ),
      ComputationHubAction(
        icon: PIcons.manage_search_rounded,
        title: _l.chartHubPatternSearch,
        subtitle: _l.chartHubPatternSearchSubtitle,
        accent: AppTheme.warning,
        onTap: () => Navigator.pushNamed(
          context,
          '/pattern_search',
          arguments: {
            'jdUt': w.currentJd,
            if (_caseData?['caseId'] != null) 'caseId': _caseData!['caseId'],
            if (_caseData?['chartId'] != null)
              'chartId': _caseData!['chartId'],
            if (_caseData?['caseTitle'] != null)
              'caseTitle': _caseData!['caseTitle'],
            if (w.siderealAyanamsa != null)
              'siderealAyanamsa': w.siderealAyanamsa,
            if (w.siderealConfig != null) 'siderealConfig': w.siderealConfig,
          },
        ),
      ),
      ComputationHubAction(
        icon: PIcons.linear_scale_rounded,
        title: _l.chartHubTimeline,
        subtitle: _l.chartHubTimelineSubtitle,
        onTap: () => _openTimelineScrubber(
          w,
          arguments: {
            'jdUt': w.currentJd,
            'hasLocation': w.hasLocation,
            'lat': w.lat,
            'lon': w.lon,
            'locationName':
                (_caseData?['location'] as String?) ?? 'Chart Location',
            'hsys': w.hsys,
            'returnJdOnApply': true,
            if (_currentCaseId != null) 'caseId': _currentCaseId,
            if (_currentChartId != null) 'chartId': _currentChartId,
            if (_currentCaseTitle != null) 'caseTitle': _currentCaseTitle,
            if (w.siderealAyanamsa != null)
              'siderealAyanamsa': w.siderealAyanamsa,
            if (w.siderealConfig != null)
              'siderealConfig': w.siderealConfig,
            if (_timeline != null && _timeline!.isPersonalTransitContext) ...{
              'referenceJdUt': _timeline!.spec.referenceJdUt ?? w.natalJd,
              'referenceCharts':
                  _timeline!.spec.referenceCharts.map((r) => r.toWire()).toList(),
              'activityMode': 'transits',
            },
          },
        ),
      ),
    ];
  }

  Widget _switcherPill({
    required Key key,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
    required String label,
    Widget? leading,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    Color? inactiveBorderColor,
    String? semanticLabel,
    bool showLabel = false,
  }) {
    final name = semanticLabel ?? label;
    // An icon is the control. The words stay as the accessible name and the
    // tooltip, so a bare icon never fails F6 or Label in Name. Selected is a
    // fill plus a bar, not a colour change alone. Pills whose words are state
    // (the varga in view) keep them visible.
    final iconOnly = leading != null && !showLabel;
    return TouchTarget(
      child: Tooltip(
        message: name,
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          selected: active,
          label: name,
          excludeSemantics: true,
          child: ButtonInkWell(
            key: key,
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              constraints: iconOnly
                  ? const BoxConstraints(minWidth: 44, minHeight: 44)
                  : null,
              padding: iconOnly ? const EdgeInsets.all(8) : padding,
              decoration: BoxDecoration(
                color: active
                    ? activeColor.withValues(alpha: 0.22)
                    : AppTheme.surface.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active
                      ? activeColor
                      : (inactiveBorderColor ?? AppTheme.border),
                  width: active ? 1.6 : 1,
                ),
              ),
              child: iconOnly
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(width: 22, height: 22, child: FittedBox(child: leading)),
                        AnimatedContainer(
                          duration: AppMotion.fast,
                          margin: const EdgeInsets.only(top: 3),
                          width: active ? 14 : 0,
                          height: 2,
                          decoration: BoxDecoration(
                            color: activeColor,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (leading != null) ...[leading, const SizedBox(width: 4)],
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: active ? activeColor : AppTheme.textMuted,
                            fontSize: 11,
                            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChartStyleSwitcher(WindingController w) {
    final style = _effectiveChartStyle;
    final labelStyle = _effectiveVedicLabelStyle;
    final showNakshatras = _effectiveShowNakshatras;
    final mansions = _effectiveMansions;
    // Nakshatras, vargas and square charts are sign-based: not defined there.
    final sky = _isSky;
    return Container(
      key: const Key('chart_style_switcher'),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final opt in [
            if (!sky || _skyRing != null)
              ('western_wheel', _l.chartStyleWheel, PIcons.adjust_rounded, _l.chartStyleWheelSemantic),
            ('actual_sky', _l.chartStyleSky, PIcons.public_rounded, _l.chartStyleSkySemantic),
            if (!sky) ...[
              ('vedic_north', _l.chartStyleNorthSq, PIcons.grid_view_rounded, _l.chartStyleNorthSqSemantic),
              ('vedic_south', _l.chartStyleSouthSq, PIcons.apps_rounded, _l.chartStyleSouthSqSemantic),
            ],
          ])
            _switcherPill(
              semanticLabel: opt.$4,
              key: Key('chart_style_${opt.$1}'),
              active: style == opt.$1,
              activeColor: AppTheme.secondary,
              leading: Icon(
                opt.$3,
                size: 13,
                color:
                    style == opt.$1 ? AppTheme.secondary : AppTheme.textMuted,
              ),
              label: opt.$2,
              onTap: () {
                setState(() => _chartStyleOverride = opt.$1);
                if (opt.$1.startsWith('vedic_') && _liveDashaTimeline == null) {
                  _refreshChartDasha(w);
                }
              },
            ),
          if (!sky)
          _switcherPill(
            key: const Key('chart_nakshatras_toggle_btn'),
            active: showNakshatras,
            activeColor: AppTheme.gold,
            inactiveBorderColor: AppTheme.border.withValues(alpha: 0.5),
            leading: NakshatraPictogramIcon(
              index: 7,
              size: 12,
              color: showNakshatras ? AppTheme.gold : AppTheme.textMuted,
            ),
            label: _l.chartNakshatras,
            onTap: () =>
                setState(() => _showNakshatrasOverride = !showNakshatras),
          ),
          _switcherPill(
            key: const Key('chart_mansions_toggle_btn'),
            semanticLabel: _l.chartMansionsSemantic,
            active: mansions != 'off',
            activeColor: AppTheme.primary,
            inactiveBorderColor: AppTheme.border.withValues(alpha: 0.5),
            leading: ExcludeSemantics(
              child: Text('☽',
                  style: TextStyle(
                      color: mansions != 'off' ? AppTheme.primary : AppTheme.textMuted,
                      fontSize: 12,
                      fontFamily: 'AstroSymbols')),
            ),
            label: _l.chartMansions,
            onTap: () => setState(() => _mansionsOverride = mansions != 'off'
                ? 'off'
                : (_effectiveBaseSettings.lunarMansions == 'stars' ? 'stars' : 'equal')),
          ),
          if (mansions != 'off')
            for (final m in [
              ('equal', _l.chartMansionsEqual, _l.chartMansionsEqualSemantic, '='),
              ('stars', _l.chartMansionsStars, _l.chartMansionsStarsSemantic, '★'),
            ])
              _switcherPill(
                semanticLabel: m.$3,
                key: Key('chart_mansions_${m.$1}'),
                active: mansions == m.$1,
                activeColor: AppTheme.primary,
                label: m.$2,
                leading: Text(m.$4,
                    style: TextStyle(
                        color: mansions == m.$1 ? AppTheme.primary : AppTheme.textMuted,
                        fontSize: 14)),
                onTap: () => setState(() => _mansionsOverride = m.$1),
              ),
          if (style.startsWith('vedic_'))
            for (final vs in [
              ('vedic_abbr', 'Ab', _l.chartVedicLabelAbbr),
              ('western_glyphs', '☉', _l.chartVedicLabelGlyphs),
              ('both', '☉Ab', _l.chartVedicLabelBoth),
            ])
              _switcherPill(
                semanticLabel: vs.$3,
                key: Key('vedic_label_style_${vs.$1}'),
                active: labelStyle == vs.$1,
                activeColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                inactiveBorderColor: AppTheme.border.withValues(alpha: 0.45),
                label: vs.$2,
                onTap: () => setState(() => _vedicLabelStyleOverride = vs.$1),
              ),
          if (!sky) _buildVargaSwitcherPill(w),
          if (!sky && w.vargaDivision != 'D1')
            _switcherPill(
              key: const Key('chart_varga_reset_d1_btn'),
              active: false,
              activeColor: AppTheme.gold,
              inactiveBorderColor: AppTheme.gold.withValues(alpha: 0.65),
              label: '× D1',
              semanticLabel: _l.chartVargaBackToD1,
              onTap: () => _setChartVarga(w, 'D1'),
            ),
        ],
      ),
    );
  }

  Widget _buildVargaSwitcherPill(WindingController w) {
    final isDivisional = w.vargaDivision != 'D1';
    final meta = vargaMetaForCode(w.vargaDivision);
    return _switcherPill(
      key: const Key('chart_varga_switcher_btn'),
      showLabel: true,
      active: isDivisional,
      activeColor: AppTheme.gold,
      inactiveBorderColor: AppTheme.border.withValues(alpha: 0.55),
      leading: Icon(
        PIcons.expand_circle_down_outlined,
        size: 13,
        color: isDivisional ? AppTheme.gold : AppTheme.textMuted,
      ),
      label: isDivisional ? '${w.vargaDivision} ${meta.sanskrit}' : 'D1–D150',
      semanticLabel: isDivisional
          ? _l.chartVargaCurrentSemantic(w.vargaDivision, meta.sanskrit)
          : _l.chartVargaChooseSemantic,
      onTap: () => _openVargaAccordion(w),
    );
  }

  /// The mansion the chart's Moon is in, with its birth reading; null when the
  /// mansions are off or the chart has no Moon.
  Widget? _buildMoonMansionBanner(WindingController w) {
    final starts = _mansionStartsFor(w);
    final moon = w.planets.where((p) => p['name'] == 'Moon').firstOrNull;
    if (starts == null || moon == null) return null;
    final i = mansionIndexFor((moon['lon'] as num).toDouble(), starts);
    final m = kMansionKbCatalog[i];
    return Material(
      color: AppTheme.primary.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.35)),
      ),
      child: ButtonInkWell(
        key: const Key('chart_moon_mansion_banner'),
        borderRadius: BorderRadius.circular(10),
        onTap: () =>
            showMansionTooltipPopover(context, i, starts: starts, natal: true),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Text('☽',
                    style: TextStyle(
                        color: AppTheme.primary,
                        fontSize: 18,
                        fontFamily: 'AstroSymbols')),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _l.chartMoonMansion(m.name, '${m.number}'),
                      style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700),
                    ),
                    Text(
                      m.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBakedDashaBanner(WindingController w) {
    final d = _liveDashaTimeline ?? w.dashaSummary;
    if (d == null) return const SizedBox.shrink();
    final nakName = (d['nakshatraName'] as String?) ?? '?';
    final pada = (d['nakshatraPada'] as num?)?.toInt() ?? 1;
    final nakLord = (d['nakshatraLord'] as String?) ?? '';
    final nakIdx = resolveNakshatraIndex(
      index: (d['nakshatraIndex'] as num?)?.toInt(),
      name: nakName,
      siderealLon: (d['seedSiderealLon'] as num?)?.toDouble(),
    );
    final active = (d['active'] as Map?)?.cast<String, dynamic>();
    final summaryLine = (active?['summaryLine'] as String?) ??
        (d['birthBalanceDisplay'] as String?) ??
        'Vimshottari Dasha';
    final isFallback = d['isFallbackLahiri'] == true;

    return Container(
      key: const Key('chart_baked_dasha_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.secondary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          if (nakIdx != null)
            Tooltip(
              message: nakshatraHoverSummary(nakIdx, pada: pada),
              child: ButtonInkWell(
                key: const Key('chart_baked_dasha_nak_tap'),
                borderRadius: BorderRadius.circular(6),
                onTap: () => showNakshatraTooltipPopover(
                  context,
                  nakIdx,
                  pada: pada,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: NakshatraPictogramIcon(
                    index: nakIdx,
                    size: 18,
                    color: AppTheme.gold,
                  ),
                ),
              ),
            )
          else
            Icon(PIcons.auto_graph_rounded, size: 16, color: AppTheme.gold),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: nakIdx != null
                  ? nakshatraHoverSummary(nakIdx, pada: pada)
                  : '$nakName P$pada ($nakLord)',
              child: ButtonInkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: nakIdx == null
                    ? null
                    : () => showNakshatraTooltipPopover(
                          context,
                          nakIdx,
                          pada: pada,
                        ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$nakName P$pada ($nakLord) • $summaryLine',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (isFallback || (d['birthBalanceDisplay'] != null))
                      Text(
                        _l.chartDashaBalance('${d['birthBalanceDisplay'] ?? '—'}') +
                        (isFallback ? ' • ${_l.chartLahiriSidereal}' : ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: AppDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _openDashaView(w),
            child: Text(
              _l.chartDashaExplorer,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Square (rashi) charts place bodies whole-sign from the Lagna, but D1 keeps
  /// the natal house system's `house`; show the house the chart actually draws.
  Map<String, dynamic> _inspectorPlanet(
    WindingController w,
    Map<String, dynamic> p,
  ) {
    final style = _effectiveChartStyle;
    if (!w.hasHouses || (style != 'vedic_north' && style != 'vedic_south')) {
      return p;
    }
    final ascSign = ((((w.asc % 360.0) + 360.0) % 360.0) ~/ 30) % 12;
    return {
      ...p,
      'house': VedicSquareChartGeometry.northIndianHouseForSign(
        VedicSquareChartGeometry.planetSignIndex(p),
        ascSign,
      ),
    };
  }

  /// Small, dismissible beta pill pinned to the wheel's corner. It explains
  /// the beta and links to the anonymous feedback sheet; it is a real button,
  /// so keyboard and screen-reader users get the same information as pointers.
  Widget _withBetaBadge(Widget wheel) {
    if (_betaNoticeDismissed) return wheel;
    return Stack(
      children: [
        wheel,
        Positioned(
          top: 4,
          right: 4,
          child: BetaNoticeBadge(
            onDismiss: () => setState(() => _betaNoticeDismissed = true),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(WindingController w, double size) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showUncertainty = !w.hasHouses || w.windowHours > 0.01;
        final showBakedDashas = _shouldShowBakedDashas(w);
        final moonMansion = _buildMoonMansionBanner(w);
        final effectiveDasha = _liveDashaTimeline ?? w.dashaSummary;
        final activeDasha =
            (effectiveDasha?['active'] as Map?)?.cast<String, dynamic>();
        final navButtons = _buildActionNavButtons(w);
        Widget buildInspector() => _selectedPlanetIndex != null &&
                _selectedPlanetIndex! < w.planets.length
            ? _PlanetInspectorCard(
                lat: w.hasLocation ? w.lat : null,
                lon: w.hasLocation ? w.lon : null,
                planet: _inspectorPlanet(w, w.planets[_selectedPlanetIndex!]),
                jdUt: w.currentJd,
                aspects: w.aspects,
                activeDasha: showBakedDashas ? activeDasha : null,
                nakshatraOffsetDeg: _effectiveNakshatraOffset(w),
                mansionStarts: _mansionStartsFor(w),
                masterOfNativityReport: _shouldShowMasterOfNativity(w)
                    ? _masterOfNativityReport
                    : null,
                masterPlanetName: _masterOfNativityPlanetName(w),
                onClose: () => setState(() => _selectedPlanetIndex = null),
              )
            : const SizedBox.shrink();
        final inspector = _selectedPlanetIndex != null &&
                _selectedPlanetIndex! < w.planets.length
            ? _live(buildInspector)
            : null;
        final stepControls = _StepControls(
          controller: w,
          stepOptions: _stepOptions,
          selectedStep: _selectedStep,
          onStepSelected: (i) => setState(() => _selectedStep = i),
        );
        final analysisPanel = _AnalysisTabPanel(
          controller: w,
          onLotTapped: (lot) => showLotCard(context,
              lotName: lot, chartArgs: _natalNavArgs()),
          activeTab: _activeTab,
          selectedPlanetIndex: _selectedPlanetIndex,
          onTabChanged: (t) {
            setState(() => _activeTab = t);
            if (t == 2 && _arabicPartsEnabled && _arabicParts.isEmpty) {
              _refreshArabicParts();
            } else if (t == 5) {
              _refreshFixedStars();
            } else if (t == 7) {
              _refreshAsteroids();
            }
          },
          onPlanetTapped: (idx) => setState(() =>
              _selectedPlanetIndex = (_selectedPlanetIndex == idx ? null : idx)),
          arabicParts: _ArabicPartsTabConfig(
            enabled: _arabicPartsEnabled,
            showOnWheel: _showArabicPartsOnWheel,
            query: _arabicPartsQuery,
            category: _arabicPartsCategory,
            traditionalOnly: _arabicPartsTraditionalOnly,
            pinnedIds: _pinnedArabicPartIds,
            parts: _arabicParts,
            totalCatalog: _arabicPartsTotalCatalog,
            effectiveDay: _arabicPartsEffectiveDay,
            onToggleEnabled: (v) {
              setState(() {
                _arabicPartsEnabled = v;
                if (!v) _showArabicPartsOnWheel = false;
              });
              if (v) _refreshArabicParts();
            },
            onToggleOnWheel: (v) {
              setState(() {
                _showArabicPartsOnWheel = v;
                if (v && _pinnedArabicPartIds.isEmpty) {
                  _pinnedArabicPartIds = {'fortune', 'spirit'};
                }
              });
              if (v || _arabicPartsEnabled) _refreshArabicParts();
            },
            onQueryChanged: (q) {
              setState(() => _arabicPartsQuery = q);
              _refreshArabicParts();
            },
            onCategoryChanged: (cat) {
              setState(() => _arabicPartsCategory = cat);
              _refreshArabicParts();
            },
            onToggleTraditionalOnly: (v) {
              setState(() => _arabicPartsTraditionalOnly = v);
              _refreshArabicParts();
            },
            onTogglePin: _toggleArabicPartPin,
          ),
          fixedStars: _FixedStarsTabConfig(
            showOnWheel: _showFixedStarsOnWheel,
            catalog: _fixedStarCatalog,
            orbDeg: _fixedStarOrbDeg,
            conjunctionsOnly: _fixedStarConjunctionsOnly,
            query: _fixedStarsQuery,
            pinnedIds: _pinnedFixedStarIds,
            stars: _fixedStars,
            totalCatalog: _fixedStarsTotalCatalog,
            onToggleOnWheel: (v) {
              setState(() => _showFixedStarsOnWheel = v);
              _refreshFixedStars();
            },
            onCatalogChanged: (cat) {
              setState(() => _fixedStarCatalog = cat);
              _refreshFixedStars();
            },
            onOrbChanged: (orb) {
              setState(() => _fixedStarOrbDeg = orb);
              _refreshFixedStars();
            },
            onToggleConjunctionsOnly: (v) {
              setState(() => _fixedStarConjunctionsOnly = v);
              _refreshFixedStars();
            },
            onQueryChanged: (q) => setState(() => _fixedStarsQuery = q),
            onTogglePin: _toggleFixedStarPin,
          ),
          asteroids: _AsteroidsTabConfig(
            showOnWheel: _showAsteroidsOnWheel,
            tier: _asteroidTier,
            orbDeg: _asteroidOrbDeg,
            conjunctionsOnly: _asteroidConjunctionsOnly,
            query: _asteroidsQuery,
            pinnedIds: _pinnedAsteroidIds,
            asteroids: _asteroids,
            totalCatalog: _asteroidsTotalCatalog,
            catalogHits: _asteroidCatalogHits,
            onToggleOnWheel: (v) {
              setState(() => _showAsteroidsOnWheel = v);
              _refreshAsteroids();
            },
            onTierChanged: (tier) {
              setState(() => _asteroidTier = tier);
              _refreshAsteroids();
            },
            onOrbChanged: (orb) {
              setState(() => _asteroidOrbDeg = orb);
              _refreshAsteroids();
            },
            onToggleConjunctionsOnly: (v) {
              setState(() => _asteroidConjunctionsOnly = v);
              _refreshAsteroids();
            },
            onQueryChanged: _searchAsteroidCatalog,
            onTogglePin: _toggleAsteroidPin,
          ),
          dashas: _DashaTabConfig(
            showTab: showBakedDashas,
            data: effectiveDasha,
            loading: _loadingChartDasha,
            subscribed: _dashaSubscribed,
            expandedPaths: _expandedChartDashaPaths,
            onTogglePath: (path) {
              setState(() {
                if (_expandedChartDashaPaths.contains(path)) {
                  _expandedChartDashaPaths.remove(path);
                } else {
                  _expandedChartDashaPaths.add(path);
                }
              });
            },
            onOpenFull: () => _openDashaView(w),
            onToggleSubscribe: () => _toggleChartDashaSubscription(w),
          ),
        );

        final windingOverlay = _live(() => AnimatedSwitcher(
              duration: AppMotion.base,
              child: w.isDragging
                  ? _WindingOverlay(controller: w)
                  : const SizedBox.shrink(),
            ));
        final statusHeaderWidgets = <Widget>[
          _live(() => _JdStatusBar(
            controller: w,
            isInCase: _isSavedInCase,
            title: resolveChartTitle(_caseData, fallback: _l.chartFallbackChart),
            locationName: _caseData?['location'] as String?,
            onSave: () => _openSaveOrAttachSheet(w),
            onManageCase: () => _openSaveOrAttachSheet(w),
            caseLabel: _currentCaseTitle,
            onRevertToStart: () => _revertToStartingEpoch(w),
            onDeriveWoundChart: () => _deriveChartFromMoment(
              w,
              jdUt: w.currentJd,
              label:
                  '${resolveChartTitle(_caseData, fallback: "Chart")} (Wound)',
              sourceFormat: 'parabola_derived_wound',
            ),
            onAddWoundAsOuterRing: () => _addWoundChartAsOuterTransitRing(w),
          )),
          const SizedBox(height: 10),
          _buildQuickSettingsRow(w),
          if (showUncertainty) ...[
            const SizedBox(height: 10),
            _buildUncertaintyBanner(w),
          ],
          if (showBakedDashas && effectiveDasha != null) ...[
            const SizedBox(height: 10),
            _buildBakedDashaBanner(w),
          ],
          if (moonMansion != null) ...[
            const SizedBox(height: 10),
            moonMansion,
          ],
        ];

        if (constraints.maxWidth >= 900) {
          final maxH = constraints.hasBoundedHeight
              ? constraints.maxHeight - 108.0
              : 540.0;
          // 720 px leaves room for the controls on a desktop monitor. A wall-sized
          // window (Vision Pro, Quest, a 4K TV) gives the wheel most of its height.
          final double roomyWheel = math.max(720.0, maxH * 0.72);
          final availableLeftWidth =
              ((constraints.maxWidth - 52.0) * _desktopChartRatio)
                  .clamp(240.0, math.max<double>(920.0, roomyWheel));
          final desktopWheelSize =
              math.min(maxH, availableLeftWidth).clamp(240.0, roomyWheel);
          return Container(
            key: const Key('chart_desktop_wide_layout'),
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: (_desktopChartRatio * 100).round().clamp(32, 70),
                  child: SingleChildScrollView(
                    physics: w.isDragging
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    child: Column(
                      children: [
                        ..._buildWheelOverlayBanners(w),
                        Center(
                          child: ChartZoomResizeFrame(
                            baseSize: desktopWheelSize,
                            minSize: 200.0,
                            maxSize: math.min(
                              math.max(900.0, roomyWheel),
                              math.max(240.0, availableLeftWidth - 8.0),
                            ),
                            interactionLocked:
                                w.isDragging || _draggingPlanetIndex != null,
                            onTwistStart: _onWheelTwistStart,
                            onTwistUpdate: _onWheelTwistUpdate,
                            onTwistEnd: _onWheelTwistEnd,
                            builder: (effectiveSize) => _live(
                              () => _withBetaBadge(
                                _buildWheelView(w, effectiveSize),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Center(child: _buildChartStyleSwitcher(w)),
                        const SizedBox(height: 8),
                        windingOverlay,
                        const SizedBox(height: 12),
                        stepControls,
                      ],
                    ),
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: const Key('chart_desktop_split_handle'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) {
                      if (constraints.maxWidth <= 0) return;
                      setState(() {
                        _desktopChartRatio = (_desktopChartRatio +
                                details.delta.dx / constraints.maxWidth)
                            .clamp(0.32, 0.70);
                      });
                    },
                    child: SizedBox(
                      width: 20,
                      child: Center(
                        child: Container(
                          width: 4,
                          height: 48,
                          decoration: BoxDecoration(
                            color: AppTheme.border.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: ((1.0 - _desktopChartRatio) * 100).round().clamp(30, 68),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...statusHeaderWidgets,
                        const SizedBox(height: 12),
                        ...navButtons,
                        if (AdEditionPolicy.adsAllowed)
                          const AdBannerSlot(slot: AdSlot.chartFooter),
                        if (inspector != null) ...[
                          const SizedBox(height: 12),
                          inspector,
                        ],
                        const SizedBox(height: 12),
                        _buildActiveTransitsPanel(w),
                        const SizedBox(height: 14),
                        analysisPanel,
                        ..._numerologySection(w),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final mobileWheelSize = constraints.hasBoundedHeight
            ? math.min(size, math.max(220.0, constraints.maxHeight - 150.0))
            : size;

        return SingleChildScrollView(
          physics: w.isDragging ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Column(
            children: [
              // Whose chart, which moment, and Save stay above the wheel; the
              // quick settings and banners wait below it (F10).
              statusHeaderWidgets.first,
              const SizedBox(height: 8),
              ..._buildWheelOverlayBanners(w),
              ChartZoomResizeFrame(
              baseSize: mobileWheelSize,
              minSize: 180.0,
              maxSize: (constraints.maxWidth - 24.0).clamp(220.0, 560.0),
              interactionLocked:
                  w.isDragging || _draggingPlanetIndex != null,
              onTwistStart: _onWheelTwistStart,
              onTwistUpdate: _onWheelTwistUpdate,
              onTwistEnd: _onWheelTwistEnd,
              builder: (effectiveSize) => _live(
                () => _withBetaBadge(_buildWheelView(w, effectiveSize)),
              ),
            ),
              const SizedBox(height: 8),
              Center(child: _buildChartStyleSwitcher(w)),
              const SizedBox(height: 8),
              windingOverlay,
              const SizedBox(height: 8),
              ...navButtons,
              const SizedBox(height: 12),
              ...statusHeaderWidgets.skip(2),
              if (AdEditionPolicy.adsAllowed)
                const AdBannerSlot(slot: AdSlot.chartFooter),
              if (inspector != null) ...[
                const SizedBox(height: 12),
                inspector,
              ],
              const SizedBox(height: 12),
              stepControls,
              const SizedBox(height: 16),
              _buildActiveTransitsPanel(w),
              const SizedBox(height: 16),
              analysisPanel,
              ..._numerologySection(w),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  /// Numerology card, only while that lens is on. Date fallbacks match the edit
  /// sheet's; a saved chart's own record overrides them inside the card.
  List<Widget> _numerologySection(WindingController w) {
    if (!AppThemeController.instance.isExperimentUnlocked(kNumerologyExperiment)) {
      return const [];
    }
    final data = _caseData ?? const <String, dynamic>{};
    final sq = (data['sparseQuery'] as Map?)?.cast<String, dynamic>();
    final dt = jdToUtcDateTime(w.natalJd);
    int part(String k, int fallback) =>
        (data[k] as num?)?.toInt() ?? (sq?[k] as num?)?.toInt() ?? fallback;
    final cid = _currentCaseId, chid = _currentChartId;
    return [
      const SizedBox(height: 16),
      NumerologyCard(
        key: ValueKey('numerology_${cid}_${chid}_${w.natalJd}'),
        caseId: chid == null ? null : cid,
        chartId: cid == null ? null : chid,
        year: part('year', dt.year),
        month: part('month', dt.month),
        day: part('day', dt.day),
        datePrecision: (data['datePrecision'] as String?) ?? 'exact_date',
        zodiacMode: w.zodiacMode,
      ),
    ];
  }

  Widget _buildWheelTooltipsToggleChip() {
    final enabled = AppThemeController.instance.accessibility.chartHoverTooltips;
    final color = enabled ? AppTheme.secondary : AppTheme.textMuted;
    return Tooltip(
      message: enabled
          ? _l.chartWheelNotesOnTooltip
          : _l.chartWheelNotesOffTooltip,
      child: Semantics(
        enabled: true,
        toggled: enabled,
        child: Material(
          color:
              enabled ? AppTheme.secondary.withValues(alpha: 0.14) : AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          child: ButtonInkWell(
            key: const Key('chart_tooltips_toggle_btn'),
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              final ctrl = AppThemeController.instance;
              ctrl.updateAccessibility(
                ctrl.accessibility
                    .copyWith(chartHoverTooltips: !enabled),
              );
              setState(() => _hoveredWheelHit = null);
            },
            child: Container(
              constraints: BoxConstraints(minHeight: AppDensity.minTap(context)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: enabled ? AppTheme.secondary : AppTheme.border,
                  width: enabled ? 1.2 : 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    enabled
                        ? PIcons.touch_app_rounded
                        : PIcons.visibility_off_rounded,
                    size: 14,
                    color: color,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      enabled ? _l.chartWheelNotes : _l.chartWheelNotesOff,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: enabled ? AppTheme.secondary : AppTheme.text,
                        fontSize: 11,
                        fontWeight: enabled ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSettingsRow(WindingController w) {
    final showTransits = _canToggleTransits && _biwheelOuterChartArgs == null;
    final showSourceToggle = _hasReceivedSettings;
    return LayoutBuilder(
      builder: (context, constraints) {
        final chips = <Widget>[
          if (showSourceToggle) _buildSettingsSourceToggleChip(),
          if (showTransits)
            w.vargaDivision == 'D1'
                ? _buildTransitsToggleChip(w)
                : _buildVargaTransitsToggleChip(w),
          _buildWheelTooltipsToggleChip(),
        ];
        if (constraints.maxWidth >= 460 || chips.length == 1) {
          return Row(
            children: [
              Expanded(child: _buildQuickSettingsBar(w)),
              for (final chip in chips) ...[
                const SizedBox(width: 6),
                chip,
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildQuickSettingsBar(w),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: chips,
            ),
          ],
        );
      },
    );
  }

  Widget _buildSettingsSourceToggleChip() {
    final usingReceived = !_preferUserDefaults;
    final sourceLabel = _settingsSourceLabel;
    final color = usingReceived ? AppTheme.gold : AppTheme.primary;
    return Tooltip(
      message: usingReceived
          ? _l.chartSettingsSourceReceivedTooltip(sourceLabel)
          : _l.chartSettingsSourceMineTooltip(sourceLabel),
      child: Material(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        child: ButtonInkWell(
          key: const Key('chart_settings_source_toggle'),
          borderRadius: BorderRadius.circular(10),
          onTap: _toggleSettingsSource,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color, width: 1.1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  usingReceived
                      ? PIcons.download_done_rounded
                      : PIcons.tune_rounded,
                  size: 14,
                  color: color,
                ),
                const SizedBox(width: 5),
                Text(
                  usingReceived ? _l.chartSettingsReceived : _l.chartSettingsMyDefaults,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransitsToggleChip(WindingController w) {
    final active = _showTransitsOverlay;
    final hint = active ? _l.chartTransitsHideTooltip : _l.chartTransitsShowTooltip;
    return Tooltip(
      message: hint,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: true,
        toggled: active,
        label: _l.chartTransits,
        hint: hint,
        excludeSemantics: true,
        child: Material(
          color: active
              ? AppTheme.secondary.withValues(alpha: 0.18)
              : AppTheme.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          child: ButtonInkWell(
            key: const Key('chart_transits_toggle_btn'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setShowTransitsOverlay(!active),
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? AppTheme.secondary : AppTheme.border,
                  width: active ? 1.6 : 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PIcons.track_changes_rounded,
                    size: 22,
                    color: active ? AppTheme.secondary : AppTheme.textMuted,
                  ),
                  AnimatedContainer(
                    duration: AppMotion.fast,
                    margin: const EdgeInsets.only(top: 3),
                    width: active ? 14 : 0,
                    height: 2,
                    decoration: BoxDecoration(
                      color: AppTheme.secondary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Varga-view "show transits" toggle: gold to match the divisional theme,
  /// and it projects transits into the divisional chart instead of D1.
  Widget _buildVargaTransitsToggleChip(WindingController w) {
    final active = _showTransitsOverlay;
    final hint =
        active ? _l.chartVargaHideTransitsTooltip : _l.chartVargaShowTransitsTooltip;
    return Tooltip(
      message: hint,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: true,
        toggled: active,
        label: _l.chartVargaTransits,
        hint: hint,
        excludeSemantics: true,
        child: Material(
          color: active
              ? AppTheme.gold.withValues(alpha: 0.18)
              : AppTheme.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          child: ButtonInkWell(
            key: const Key('chart_varga_transits_toggle_btn'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setShowTransitsOverlay(!active),
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? AppTheme.gold : AppTheme.border,
                  width: active ? 1.6 : 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PIcons.track_changes_rounded,
                    size: 22,
                    color: active ? AppTheme.gold : AppTheme.textMuted,
                  ),
                  AnimatedContainer(
                    duration: AppMotion.fast,
                    margin: const EdgeInsets.only(top: 3),
                    width: active ? 14 : 0,
                    height: 2,
                    decoration: BoxDecoration(
                      color: AppTheme.gold,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSettingsBar(WindingController w) {
    return Semantics(
      button: true,
      label: _l.chartQuickSettingsSemantic(_houseSystemLabel(w.hsys), w.zodiacMode, w.bodyIds.length),
      excludeSemantics: true,
      child: ButtonInkWell(
      onTap: _openSettingsSheet,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: BoxConstraints(minHeight: AppDensity.minTap(context)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Flexible(
              child: _pill(_houseSystemLabel(w.hsys), AppTheme.secondary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                w.zodiacMode,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.text, fontSize: 11),
              ),
            ),
            Flexible(
              child: Text(
                _l.chartBodiesCount(w.bodyIds.length),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ),
            const SizedBox(width: 4),
            Icon(PIcons.keyboard_arrow_down,
                size: 16, color: AppTheme.textMuted),
          ],
        ),
      ),
    ));
  }

  Widget _pill(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      );

  Widget _buildActiveTransitsPanel(WindingController w) {
    final tlFrame = _timeline?.currentFrame;
    final hasStaticBiwheel =
        _biwheelOuterChartArgs != null && _comparisonCrossAspects.isNotEmpty;
    final hasPinnedRing =
        !hasStaticBiwheel && _pinnedTransitRings.isNotEmpty;
    final isLiveBiwheel = !hasStaticBiwheel &&
        !hasPinnedRing &&
        _showTransitsOverlay &&
        _biwheelScrubMode &&
        tlFrame != null;
    final isBiwheel = hasStaticBiwheel || hasPinnedRing || isLiveBiwheel;

    final List<Map<String, dynamic>> rawList;
    final String panelHeading;
    final String dateStr;

    if (hasStaticBiwheel) {
      rawList = _comparisonCrossAspects;
      panelHeading = _l.chartPanelBiwheelCrossAspects;
      dateStr = resolveChartTitle(_biwheelOuterChartArgs, fallback: _l.chartRingOuter);
    } else if (hasPinnedRing) {
      rawList = _pinnedTransitRings.last.crossAspects;
      panelHeading = _l.chartPanelOuterRingAspects;
      dateStr = _pinnedTransitRings.last.utcDatetime;
    } else if (isLiveBiwheel && tlFrame.crossAspects.isNotEmpty) {
      rawList = tlFrame.crossAspects;
      panelHeading = _l.chartPanelRelevantTransits;
      dateStr = formatChartMoment(tlFrame.jdUt,
          lat: w.lat, lon: w.lon, hasLocation: w.hasLocation);
    } else {
      rawList = w.aspects;
      panelHeading = isLiveBiwheel
          ? _l.chartPanelRelevantTransits
          : _l.chartPanelActiveAspects;
      dateStr = isLiveBiwheel
          ? formatChartMoment(tlFrame.jdUt,
              lat: w.lat, lon: w.lon, hasLocation: w.hasLocation)
          : w.displayMoment;
    }

    final sorted = List<Map<String, dynamic>>.from(rawList)
      ..sort(
        (a, b) => ((a['orbDeg'] as num?)?.toDouble() ?? 99.0)
            .compareTo((b['orbDeg'] as num?)?.toDouble() ?? 99.0),
      );
    final topItems = sorted.take(isBiwheel ? 4 : 3).toList();

    return Container(
      key: const Key('chart_active_transits_panel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                PIcons.menu_book_rounded,
                size: 15,
                color: AppTheme.secondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  panelHeading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              if (_canToggleTransits &&
                  !_showTransitsOverlay &&
                  _biwheelOuterChartArgs == null)
                ButtonInkWell(
                  key: const Key('chart_panel_enable_transits_btn'),
                  onTap: () => _setShowTransitsOverlay(true),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.secondary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.secondary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _l.chartPanelAddTransits,
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              else
                Text(
                  _l.chartPanelTapCardHint,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (topItems.isEmpty)
            TransitTooltipCard(
              key: const Key('chart_transit_tooltip_0'),
              compact: true,
              title: isBiwheel
                  ? _l.chartPanelNoCrossAspects(dateStr)
                  : _l.chartPanelClearHorizon(dateStr),
              subtitle: _l.chartPanelScrubHint,
              headline: tlFrame?.activityLabel ?? _l.chartPanelPlanetaryCycles,
              dateDisplay: dateStr,
              accentColor: AppTheme.secondary,
            )
          else
            for (var i = 0; i < topItems.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Builder(
                builder: (context) {
                  final asp = topItems[i];
                  final bodyA = (asp['bodyA'] as String?) ?? '';
                  final bodyB = (asp['bodyB'] as String?) ?? '';
                  final aspName = (asp['aspectName'] as String?) ?? '';
                  final orb = (asp['orbDeg'] as num?)?.toDouble();
                  final applying = asp['isApplying'] as bool?;
                  final aspectGlyph = kAspectGlyphs[aspName] ?? aspName;
                  final col = kAspectColors[aspName] ?? AppTheme.secondary;
                  final nameA = localizeAstroName(_l, bodyA);
                  final nameB = localizeAstroName(_l, bodyB);
                  final aspLocal = localizeAstroName(_l, aspName).toLowerCase();
                  final cardTitle = isBiwheel
                      ? '${bodyGlyph(bodyA)} $nameA (T) $aspectGlyph ${bodyGlyph(bodyB)} $nameB (N)'
                      : '${bodyGlyph(bodyA)} $nameA $aspectGlyph ${bodyGlyph(bodyB)} $nameB';
                  final chartTag = asp['chartLabel'] as String?;
                  return TransitTooltipCard(
                    key: Key('chart_transit_tooltip_$i'),
                    compact: true,
                    title: cardTitle,
                    subtitle: isBiwheel
                        ? _l.chartTransitingToNatal(nameA, aspLocal, nameB, dateStr)
                        : '$nameA $aspLocal $nameB • $dateStr',
                    bodyA: bodyA,
                    bodyB: bodyB,
                    aspectName: aspName,
                    headline: tlFrame?.activityLabel,
                    orbDeg: orb,
                    isApplying: applying,
                    dateDisplay: dateStr,
                    chartLabel: chartTag,
                    accentColor: col,
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildEmbeddedTimelineDock(WindingController w) {
    final tl = _timeline;
    if (tl == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: tl,
      builder: (context, _) {
        final spanYears = tl.spec.spanDays / 365.25;
        final isFullSpan = spanYears > 5000.0;
        final isRolling = !isFullSpan && spanYears <= 32.0;
        final isCycleMap = !isFullSpan && spanYears > 32.0 && spanYears <= 210.0;

        return Material(
          color: AppTheme.surface,
          child: SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: AppDensity.minTap(context) > 0 ? AppDensity.minTap(context) : 24,
                    child: Row(
                      children: [
                        Icon(
                          PIcons.timeline_rounded,
                          size: 14,
                          color: AppTheme.secondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            key: const Key('chart_timeline_header'),
                            _biwheelScrubMode
                                ? _l.chartTimelineBiwheelHeader('${tl.spec.title}')
                                : _l.chartTimelineEphemerisHeader('${tl.spec.title}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                        TouchTarget(child: Semantics(
                          button: true,
                          label: _currentCaseId != null
                              ? _l.chartTimelineSaveMomentSemantic
                              : _l.chartTimelineOpenMomentSemantic,
                          excludeSemantics: true,
                          child: ButtonInkWell(
                          key: const Key('timeline_derive_chart_btn'),
                          onTap: () => _deriveChartFromMoment(
                            w,
                            jdUt: tl.currentJd,
                            label: _l.chartTimelineMomentLabel(formatChartMoment(tl.currentJd, lat: w.lat, lon: w.lon, hasLocation: w.hasLocation)),
                            sourceFormat: 'parabola_derived_timeline',
                          ),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppTheme.primary.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              _currentCaseId != null ? _l.chartTimelineSaveMoment : _l.chartTimelineAddTab,
                              softWrap: false,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ))),
                        const SizedBox(width: 4),
                        if (_canToggleTransits && _showTransitsOverlay)
                          IconButton(
                            key: const Key('chart_timeline_hide_transits_btn'),
                            tooltip: _l.chartHideTransits,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.padded,
                              minimumSize: const Size.square(36),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              PIcons.visibility_off_rounded,
                              color: AppTheme.textMuted,
                              size: 16,
                            ),
                            onPressed: () => _setShowTransitsOverlay(false),
                          ),
                        IconButton(
                          key: const Key('chart_timeline_toggle_btn'),
                          tooltip: _timelineCollapsed
                              ? _l.chartTimelineExpand
                              : _l.chartTimelineCollapse,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.padded,
                            minimumSize: const Size.square(36),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            _timelineCollapsed
                                ? PIcons.keyboard_arrow_up_rounded
                                : PIcons.keyboard_arrow_down_rounded,
                            color: AppTheme.textMuted,
                            size: 18,
                          ),
                          onPressed: () => setState(
                            () => _timelineCollapsed = !_timelineCollapsed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_timelineCollapsed) ...[
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 24,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _TimelineDockChip(
                              key: const Key('chart_timeline_span_rolling'),
                              label: _l.chartTimelineHorizonChip(_rollingHalfYears.round()),
                              active: isRolling,
                              onTap: () {
                                if (!isRolling) {
                                  tl.loadRollingWindow(
                                    centerJd: nowUtcJd(),
                                    halfYears: _rollingHalfYears,
                                    referenceJdUt: w.natalJd,
                                    refs: tl.spec.referenceCharts,
                                  );
                                } else {
                                  _showRollingHorizonDialog(w);
                                }
                              },
                            ),
                            const SizedBox(width: 6),
                            _TimelineDockChip(
                              key: const Key('chart_timeline_span_life'),
                              label: _l.chartTimelineCycleMapChip(_lifeSpanYears.round()),
                              active: isCycleMap,
                              onTap: () => _openCycleMapFlow(w),
                            ),
                            const SizedBox(width: 6),
                            _TimelineDockChip(
                              key: const Key('chart_timeline_span_full'),
                              label: _l.chartTimelineFullEphemeris,
                              active: isFullSpan,
                              onTap: () => tl.loadFullEphemeris(
                                anchorJd:
                                    _biwheelScrubMode ? tl.currentJd : w.currentJd,
                                refs: tl.spec.referenceCharts,
                              ),
                            ),
                            const SizedBox(width: 6),
                            _TimelineDockChip(
                              key: const Key('chart_timeline_biwheel_toggle'),
                              label: _biwheelScrubMode
                                  ? _l.chartTimelineBiwheelTransits
                                  : _l.chartTimelineDirectWheel,
                              active: _biwheelScrubMode,
                              onTap: () {
                                setState(() {
                                  _biwheelScrubMode = !_biwheelScrubMode;
                                });
                                if (!_biwheelScrubMode) {
                                  final f = tl.currentFrame;
                                  if (f != null) {
                                    _lastAppliedTimelineJd = tl.currentJd;
                                    w.applyTimelineFrame(f);
                                  }
                                } else {
                                  if ((w.currentJd - w.natalJd).abs() > 1e-6) {
                                    w.jumpToJd(w.natalJd);
                                  }
                                  if (tl.spec.referenceCharts.isEmpty) {
                                    tl.loadSpec(
                                      tl.spec.copyWith(
                                        referenceJdUt: w.natalJd,
                                        referenceCharts: [
                                          TimelineReferenceChartModel(
                                            id: 'base',
                                            label: resolveChartTitle(
                                              _caseData,
                                              fallback: 'Base Chart',
                                            ),
                                            jdUt: w.natalJd,
                                            hasLocation:
                                                w.hasLocation && w.hasHouses,
                                            lat: w.lat,
                                            lon: w.lon,
                                            hsys: w.hsys,
                                          ),
                                        ],
                                        activityMode: 'transits',
                                      ),
                                      initialJd: tl.currentJd,
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    ChartTimelineScrubberBar(
                      key: const Key('chart_embedded_timeline_scrubber'),
                      controller: tl,
                      compact: true,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showRollingHorizonDialog(WindingController w) async {
    final tl = _timeline;
    if (tl == null) return;
    double draft = _rollingHalfYears;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(_l.chartHorizonDialogTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _l.chartHorizonDialogBody,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [1.0, 5.0, 15.0].map((halfYr) {
                  return ChoiceChip(
                    label: Text('±${halfYr.round()}Y'),
                    selected: (draft - halfYr).abs() < 0.1,
                    onSelected: (_) => setDialog(() => draft = halfYr),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_l.actionCancel),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() => _rollingHalfYears = draft);
                tl.loadRollingWindow(
                  centerJd: nowUtcJd(),
                  halfYears: draft,
                  referenceJdUt: w.natalJd,
                  refs: tl.spec.referenceCharts,
                );
                Navigator.pop(ctx);
              },
              child: Text(_l.chartApply),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCycleMapFlow(WindingController w) async {
    final tl = _timeline;
    if (tl == null) return;
    final spanYears = tl.spec.spanDays / 365.25;
    final alreadyOnCycleMap = spanYears > 32.0 && spanYears <= 210.0;
    if (!AppThemeController.instance.cycleMapConfirmed) {
      await _showCycleMapDialog(w, requireConfirmFraming: true);
      return;
    }
    if (!alreadyOnCycleMap) {
      tl.loadLifeSpan(
        birthJd: w.natalJd,
        years: _lifeSpanYears,
        refs: tl.spec.referenceCharts,
      );
    } else {
      await _showCycleMapDialog(w, requireConfirmFraming: false);
    }
  }

  Future<void> _showCycleMapDialog(
    WindingController w, {
    required bool requireConfirmFraming,
  }) async {
    final tl = _timeline;
    if (tl == null) return;
    double draft = _lifeSpanYears;
    final customCtrl = TextEditingController(text: '${draft.round()}');
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          key: Key(
            requireConfirmFraming
                ? 'cycle_map_framing_dialog'
                : 'cycle_map_adjust_dialog',
          ),
          backgroundColor: AppTheme.surface,
          title: Text(
            requireConfirmFraming
                ? _l.chartCycleMapTitle
                : _l.chartCycleMapAdjustTitle,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _l.chartCycleMapBody,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [30, 60, 84, 100, 120, 150].map((yr) {
                    final selected = draft.round() == yr;
                    return ChoiceChip(
                      label: Text('${yr}Y'),
                      selected: selected,
                      onSelected: (_) => setDialog(() {
                        draft = yr.toDouble();
                        customCtrl.text = '$yr';
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: customCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _l.chartCycleMapCustomYears,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.trim());
                    if (parsed != null) {
                      draft = parsed.clamp(1.0, 200.0);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_l.actionCancel),
            ),
            ElevatedButton(
              key: const Key('cycle_map_confirm_btn'),
              onPressed: () {
                final parsed = double.tryParse(customCtrl.text.trim()) ?? draft;
                final years = parsed.clamp(1.0, 200.0);
                AppThemeController.instance.markCycleMapConfirmed();
                setState(() => _lifeSpanYears = years);
                tl.loadLifeSpan(
                  birthJd: w.natalJd,
                  years: years,
                  refs: tl.spec.referenceCharts,
                );
                Navigator.pop(ctx);
              },
              child: Text(
                requireConfirmFraming ? _l.chartCycleMapOpen : _l.chartApply,
              ),
            ),
          ],
        ),
      ),
    );
    customCtrl.dispose();
  }

  List<Widget> _buildPlanetGlyphs(
    List<Map<String, dynamic>> planets,
    double size, {
    required int cuspsCount,
    bool hasOuter = false,
    int extraRingCount = 0,
    required double wheelAnchorLon,
    required double spreadFactor,
    bool showNakshatras = false,
    bool showMansions = false,
    String? masterOfNativityPlanetName,
    bool showMasterCrown = false,
  }) {
    final radius = size / 2;
    final s = (radius / 160.0).clamp(0.82, 1.75);
    // At least a full touch target on phones and tablets; centred, so the
    // glyph sits where it did.
    final boxW = math.max(44.0 * s, AppDensity.minTap(context));
    final boxH = math.max(36.0 * s, AppDensity.minTap(context));
    // Resolves glyph packs, overrides and the dynamic Sun/Moon exactly as the
    // wheel does; the chips draw their own retrograde/out-of-bounds badges.
    final w0 = _winding;
    final glyphResolver = ChartWheelPainter(
      planets,
      const [],
      chartLat: w0?.lat ?? 0.0,
      chartArmc: w0?.armc,
      chartObliquity: w0?.trueObliquityDeg ?? 23.4393,
      isDayChart: w0?.isDayChart ?? true,
      showRetrogradeBadge: false,
      showOobBadge: false,
    );
    final defs = _effectiveBaseSettings;
    final rawLons = planets.map((p) => (p['lon'] as num).toDouble()).toList();
    final spreadLons = computeBlendedSpreadLongitudes(
      rawLons,
      spreadFactor,
      minGapDeg: defs.planetGlyphSpreadDeg,
    );
    final baseScreenDeg = resolveWheelBaseScreenDeg(
      defs.wheelOrientation,
      defs.wheelRotationOffsetDeg,
    );
    final clockwise = defs.wheelDirection == 'clockwise';
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: cuspsCount,
      hasOuter: hasOuter,
      extraRingCount: extraRingCount,
      zodiacRingStyle: _ringStyle,
      showNakshatras: showNakshatras,
      showMansions: showMansions,
    );
    final glyphR = geom.glyphR;
    final l10n = l10nOf(context);
    final masterNorm = masterOfNativityPlanetName?.trim().toLowerCase();

    return planets.asMap().entries.map((entry) {
      final i = entry.key;
      final p = entry.value;
      final rad = wheelLonToRad(
        spreadLons[i],
        anchorLon: wheelAnchorLon,
        baseScreenDeg: baseScreenDeg,
        clockwise: clockwise,
      );
      final cx = radius + glyphR * math.cos(rad);
      final cy = radius + glyphR * math.sin(rad);
      final isDragging = _draggingPlanetIndex == i;
      final isSelected = _selectedPlanetIndex == i;
      final isRx = defs.showRetrogradeBadge && p['isRetrograde'] == true;
      final isOob = defs.showOobBadge && p['isOutOfBounds'] == true;
      final isMaster = showMasterCrown &&
          masterNorm != null &&
          masterNorm.isNotEmpty &&
          ((p['name'] as String?) ?? '').trim().toLowerCase() == masterNorm;
      final spokenLabel = formatSpokenPlanet(
        p,
        ascAnchorLon: _ascLon,
        includeClock: AppThemeController.instance.accessibility.clockFaceWheelNavigation,
      );

      return Positioned(
        left: cx - boxW * 0.5,
        top: cy - boxH * 0.5,
        width: boxW,
        height: boxH,
        child: Semantics(
          button: true,
          selected: isSelected,
          label: isMaster
              ? '$spokenLabel — ${l10n.inspectorMasterCrownBadge}'
              : spokenLabel,
          hint: l10n.chartGlyphSemanticHint,
          excludeSemantics: true,
          onTap: () => _openBodyCard(i),
          // Adjustable, like a slider: each step winds the sky by a degree.
          onIncrease: () => _semanticWind(i, 1),
          onDecrease: () => _semanticWind(i, -1),
          customSemanticsActions: {
            CustomSemanticsAction(label: l10n.chartActionWindForward10): () => _semanticWind(i, 10),
            CustomSemanticsAction(label: l10n.chartActionWindBack10): () => _semanticWind(i, -10),
            CustomSemanticsAction(label: l10n.chartActionWindNextSign): () {
              _selectedPlanetIndex = i;
              _keyWindSign(1);
            },
            CustomSemanticsAction(label: l10n.chartActionWindPrevSign): () {
              _selectedPlanetIndex = i;
              _keyWindSign(-1);
            },
            CustomSemanticsAction(label: l10n.chartActionBackToNow): () => _chartShortcuts()['chart.now']!(),
            CustomSemanticsAction(label: l10n.chartActionReadChart): _openSpokenChartBriefing,
          },
          child: Center(
            // Desktop hover previews the body; a click or tap opens its card.
            child: Tooltip(
              triggerMode: TooltipTriggerMode.manual,
              waitDuration: const Duration(milliseconds: 350),
              message: '${localizeAstroName(l10n, '${p['name']}')} · ${formatChartDegreeLabel((p['lon'] as num).toDouble(), includeSignGlyph: true, absolute: _isSky)}'
                  '${p['constellation'] is Map ? ' · ${(p['constellation'] as Map)['name']}' : ''}'
                  '${p['house'] != null && (w0?.hasHouses ?? false) ? ' · ${l10n.chartHouseLower('${p['house']}')}' : ''}'
                  '${p['isRetrograde'] == true ? ' · ℞' : ''}',
              textStyle: const TextStyle(fontFamily: 'AstroSymbols', fontSize: 12, color: Colors.white),
              child: Builder(builder: (glyphCtx) => RawGestureDetector(
              key: Key('chart_planet_glyph_$i'),
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(),
                  (instance) {
                    instance.onTap = () {
                      final opening = _selectedPlanetIndex != i;
                      setState(() => _selectedPlanetIndex = opening ? i : null);
                      if (!opening) return hideBodyTooltip();
                      // The wheel-notes toggle keeps the surface quiet for
                      // people who only want the chart; the inspector still
                      // shows this body when it is selected.
                      if (!AppThemeController
                          .instance.accessibility.chartHoverTooltips) {
                        return;
                      }
                      final box = glyphCtx.findRenderObject() as RenderBox?;
                      if (box == null || !box.attached) return;
                      _openBodyCard(i, anchor: box.localToGlobal(Offset.zero) & box.size);
                    };
                  },
                ),
                _PlanetPanRecognizer:
                    GestureRecognizerFactoryWithHandlers<_PlanetPanRecognizer>(
                  () => _PlanetPanRecognizer(),
                  (instance) {
                    instance.onStart = (d) => _onPlanetDragStart(i, d);
                    instance.onUpdate = _onPlanetDragUpdate;
                    instance.onEnd = _onPlanetDragEnd;
                    instance.onCancel = _onPlanetDragCancel;
                  },
                ),
              },
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4 * s,
                      vertical: 2 * s,
                    ),
                    decoration: BoxDecoration(
                      color: isDragging
                          ? AppTheme.primary.withValues(alpha: 0.34)
                          : isSelected
                              ? AppTheme.secondary.withValues(alpha: 0.20)
                              : AppTheme.background.withValues(alpha: 0.70),
                      borderRadius: BorderRadius.circular(14 * s),
                      border: isDragging || isSelected
                          ? Border.all(
                              color: isDragging
                                  ? AppTheme.primary
                                  : AppTheme.secondary,
                              width: 1.3)
                          : null,
                      boxShadow: (isDragging || isSelected)
                          ? [
                              BoxShadow(
                                color: (isDragging
                                        ? AppTheme.primary
                                        : AppTheme.secondary)
                                    .withValues(alpha: 0.28),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (glyphResolver.hasStyledGlyph(p))
                            SizedBox.square(
                              dimension: (isDragging ? 22.0 : 19.0) *
                                  math.min(s, 1.45),
                              child: CustomPaint(
                                painter: _BodyGlyphChipPainter(
                                  resolver: glyphResolver,
                                  body: p,
                                  color: (isDragging || isSelected)
                                      ? AppTheme.secondary
                                      : (glyphResolver.glyphStyle
                                              .overrideFor(normalizeGlyphBody(
                                                  (p['name'] as String?) ?? ''))
                                              ?.colorValue ??
                                          AppTheme.text),
                                  fontSize: (isDragging ? 20.0 : 17.0) *
                                      math.min(s, 1.45),
                                ),
                              ),
                            )
                          else
                          Text(
                            p['glyph'] as String,
                            style: TextStyle(
                              color: (isDragging || isSelected)
                                  ? AppTheme.secondary
                                  : AppTheme.text,
                              fontSize: (isDragging ? 20.0 : 17.0) *
                                  math.min(s, 1.45),
                              fontFamily: 'AstroSymbols',
                              fontWeight: FontWeight.bold,
                              shadows: isDragging
                                  ? [
                                      Shadow(
                                          color: AppTheme.secondary
                                              .withValues(alpha: 0.8),
                                          blurRadius: 8)
                                    ]
                                  : null,
                            ),
                          ),
                          if (isRx)
                            Transform.translate(
                              offset: const Offset(0, -3),
                              child: Text(
                                '℞',
                                style: TextStyle(
                                  color: AppTheme.error,
                                  fontSize: 8.5 * math.min(s, 1.35),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          if (isOob)
                            Transform.translate(
                              offset: const Offset(0, -3),
                              child: Text(
                                '⁺',
                                style: TextStyle(
                                  color: AppTheme.warning,
                                  fontSize: 8.5 * math.min(s, 1.35),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (isMaster)
                  Positioned(
                    top: -4.5 * s,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Tooltip(
                        message: l10n.inspectorMasterCrownTooltip(
                          (_masterOfNativityReport?['headlineBadge']
                                  as String?) ??
                              p['name'] as String? ??
                              '',
                        ),
                        child: Center(
                          child: SubtleCrownMark(
                            key: const Key('master_of_nativity_crown_badge'),
                            width: (8.5 * math.min(s, 1.32)).clamp(7.5, 11.2),
                            color: AppTheme.gold.withValues(alpha: 0.68),
                            strokeWidth: (0.85 * math.min(s, 1.25)).clamp(0.75, 1.05),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            ),
            )), // Builder, Tooltip
          ),
        ),
      );
    }).toList();
  }

  Future<void> _openChartAlertsAndContactDialog() async {
    final caseId = _currentCaseId;
    final chartId = _currentChartId;
    if (caseId == null || chartId == null || !ParabolaBridge.isAvailable) {
      return;
    }
    var desig =
        ((_caseData?['subjectDesignation'] as String?) ?? 'personal')
            .toLowerCase();
    var alertsOptIn = _caseData?['alertsOptIn'] == true || desig == 'self';
    final contactMap =
        (_caseData?['contactInfo'] as Map?)?.cast<String, dynamic>();
    final contactInfo =
        contactMap != null ? ChartContactInfo.fromJson(contactMap) : null;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          key: const Key('chart_view_alerts_contact_dialog'),
          backgroundColor: AppTheme.surface,
          title: Text(
            _l.chartRoleDialogTitle,
            style: TextStyle(color: AppTheme.text, fontSize: 16),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in [
                      ('self', _l.chartRoleSelf),
                      ('personal', _l.chartRolePersonal),
                      ('client', _l.chartRoleClient),
                      ('event', _l.chartRoleEvent),
                    ])
                      ChoiceChip(
                        label: Text(d.$2),
                        selected: desig == d.$1,
                        onSelected: (_) => setDlg(() {
                          desig = d.$1;
                          alertsOptIn = d.$1 == 'self';
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    desig == 'client'
                        ? _l.chartRoleClientAlerts
                        : _l.chartRoleEnableAlerts,
                    style: TextStyle(color: AppTheme.text, fontSize: 13),
                  ),
                  value: alertsOptIn,
                  onChanged: (v) => setDlg(() => alertsOptIn = v),
                ),
                if (contactInfo != null && !contactInfo.isEmpty) ...[
                  const Divider(),
                  Text(
                    _l.chartRoleContactInfo,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if ((contactInfo.phone ?? '').isNotEmpty)
                    Text(_l.chartRolePhone('${contactInfo.phone}'),
                        style: TextStyle(color: AppTheme.text, fontSize: 12.5)),
                  if ((contactInfo.email ?? '').isNotEmpty)
                    Text(_l.chartRoleEmail('${contactInfo.email}'),
                        style: TextStyle(color: AppTheme.text, fontSize: 12.5)),
                  if (contactInfo.formattedAddress.isNotEmpty)
                    Text(_l.chartRoleAddress(contactInfo.formattedAddress),
                        style: TextStyle(color: AppTheme.text, fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final vcf = ParabolaBridge().exportChartVCard(
                  caseId: caseId,
                  chartId: chartId,
                );
                if (vcf.isNotEmpty) {
                  final tmp =
                      Directory.systemTemp.createTempSync('parabola_cv_vcf_');
                  final f =
                      File('${tmp.path}${Platform.pathSeparator}contact.vcf');
                  await f.writeAsString(vcf);
                  await ParabolaPlatformService.instance.saveBackupDocument(
                    sourcePath: f.path,
                    suggestedName: 'parabola_contact.vcf',
                  );
                }
              },
              child: Text(_l.chartRoleExportVcf),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_l.actionCancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_l.actionSave),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      ParabolaBridge().updateChartMetadata(
        caseId: caseId,
        chartId: chartId,
        subjectDesignation: desig,
        alertsOptIn: alertsOptIn,
      );
      ParabolaBridge().setChartAlertSubscription(
        caseId: caseId,
        chartId: chartId,
        enabled: alertsOptIn,
      );
      NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);
      if (mounted) {
        setState(() {
          _caseData = <String, dynamic>{
            ...(_caseData ?? const {}),
            'subjectDesignation': desig,
            'alertsOptIn': alertsOptIn,
          };
        });
      }
    }
  }
}

/// Draws one planet chip's glyph through the wheel's own glyph resolution.
class _BodyGlyphChipPainter extends CustomPainter {
  final ChartWheelPainter resolver;
  final Map<String, dynamic> body;
  final Color color;
  final double fontSize;

  const _BodyGlyphChipPainter({
    required this.resolver,
    required this.body,
    required this.color,
    required this.fontSize,
  });

  @override
  void paint(Canvas canvas, Size size) => resolver.paintBodyGlyph(
        canvas,
        body,
        size.center(Offset.zero),
        fontSize,
        color,
      );

  @override
  bool shouldRepaint(_BodyGlyphChipPainter old) =>
      old.body != body ||
      old.color != color ||
      old.fontSize != fontSize ||
      old.resolver.glyphStyle != resolver.glyphStyle ||
      old.resolver.chartArmc != resolver.chartArmc;
}
