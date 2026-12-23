import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../utils/civil_time.dart';
import '../models/chart_query.dart';
import '../models/case_categories.dart';
import '../widgets/case_alerts_sheet.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../services/case_tab_session.dart';
import 'create_case_screen.dart';
import '../services/cast_session_service.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../services/workspace_tab_manager.dart';
import '../theme.dart';
import '../timeline/chart_timeline_scrubber.dart';
import '../timeline/timeline_controller.dart';
import '../timeline/timeline_models.dart';
import '../widgets/astro_info_tooltip.dart';
import '../widgets/astro_primitives.dart';
import '../widgets/cast_remote_sheet.dart';
import '../widgets/chart_avatar.dart';
import '../widgets/chart_case_actions_sheet.dart';
import '../widgets/contact_info_form.dart';
import '../widgets/export_and_send_sheet.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/qr_import_sheet.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/qr_share_sheet.dart';
import '../widgets/vault_lock_gate.dart';
import '../widgets/vault_security_dialogs.dart';
import 'chart_wheel_painter.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../accessibility/astro_semantics.dart' show announceForAccessibility;
import '../widgets/case/chart_link_sheets.dart';
import '../widgets/case/family_tree_view.dart';
import '../widgets/case/case_sheets_view.dart';
import '../widgets/case/case_document_editor.dart';

class CaseWorkspaceScreen extends StatefulWidget {
  final Map<String, dynamic>? initialCase;
  final Map<String, dynamic>? initialComparison;

  const CaseWorkspaceScreen({
    super.key,
    this.initialCase,
    this.initialComparison,
  });

  @override
  State<CaseWorkspaceScreen> createState() => _CaseWorkspaceScreenState();
}

class _CaseWorkspaceScreenState extends State<CaseWorkspaceScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  String? _pendingInitialTab;
  String? _focusCalculationId;
  // From an alert link: open this chart's transits at this moment, once.
  String? _pendingOpenChartId;
  double? _pendingTransitJd;

  String? _caseId;
  Map<String, dynamic>? _caseData;
  bool _loading = false;
  String? _error;
  bool _initializedArgs = false;

  // Compare & Multi-Wheel Scrub state
  String? _compareIdA;
  String? _compareIdB;
  final List<String> _compareSelectedIds = [];
  Map<String, dynamic>? _comparison;
  bool _comparing = false;
  TimelineController? _compareTimeline;
  final double _compareLifeYears = kDefaultLifeSpanYears;
  String _compareSpanCode = '10Y';
  bool _compareTimelineScrubbed = false;
  bool _bulkSortMode = false;
  final Set<String> _bulkSelectedChartIds = <String>{};
  ContactsCapabilities _contactsCaps = const ContactsCapabilities();
  PlatformSecurityCapabilities _platSecCaps =
      const PlatformSecurityCapabilities();
  final Map<String, Uint8List> _decryptedMediaBytes = <String, Uint8List>{};
  final List<Directory> _tempWorkDirs = <Directory>[];

  static const String _liveSkyCompareId = '__live_sky__';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _desiredTabLength, vsync: this);
    AppThemeController.instance.addListener(_onThemePrefsChanged);
    ParabolaPlatformService.instance.getContactsCapabilities().then((c) {
      if (mounted) setState(() => _contactsCaps = c);
    });
    ParabolaPlatformService.instance
        .getPlatformSecurityCapabilities()
        .then((p) {
      if (mounted) setState(() => _platSecCaps = p);
    });
  }

  bool get _showCalculationsTab =>
      AppThemeController.instance.developerOptionsEnabled ||
      _calculations.isNotEmpty;

  int get _desiredTabLength => _showCalculationsTab ? 8 : 7;

  void _onThemePrefsChanged() {
    if (!mounted) return;
    setState(() {
      _syncTabController();
    });
  }

  void _syncTabController({int? forceIndex}) {
    final targetLen = _desiredTabLength;
    if (_tabController.length != targetLen) {
      final old = _tabController;
      final idx = (forceIndex ?? old.index).clamp(0, targetLen - 1);
      _tabController = TabController(
        length: targetLen,
        vsync: this,
        initialIndex: idx,
      );
      old.dispose();
    } else if (forceIndex != null) {
      final clamped = forceIndex.clamp(0, targetLen - 1);
      if (_tabController.index != clamped) {
        _tabController.animateTo(clamped);
      }
    }
  }

  @override
  void dispose() {
    AppThemeController.instance.removeListener(_onThemePrefsChanged);
    _compareTimeline?.removeListener(_onCompareTimelineChanged);
    _compareTimeline?.dispose();
    _tabController.dispose();
    for (final dir in _tempWorkDirs) {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }
    _decryptedMediaBytes.clear();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializedArgs) return;
    _initializedArgs = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    Map<String, dynamic>? initialArgData;
    if (args is Map<String, dynamic>) {
      _caseId = args['caseId'] as String?;
      initialArgData = args['initialCaseData'] as Map<String, dynamic>?;
      _pendingInitialTab = args['initialTab'] as String?;
      _focusCalculationId = args['focusCalculationId'] as String?;
      _pendingOpenChartId = args['openChartId'] as String?;
      _pendingTransitJd = (args['transitFocusJd'] as num?)?.toDouble();
    }

    if (widget.initialCase != null) {
      _caseData = widget.initialCase;
      _caseId ??= _caseData?['id'] as String?;
      _comparison = widget.initialComparison;
      _seedCompareSelections();
      _syncTabController(
        forceIndex: _takeInitialTabIndex(),
      );
      _pendingInitialTab = null;
    } else if (initialArgData != null && !ParabolaBridge.isAvailable) {
      _caseData = initialArgData;
      _caseId ??= _caseData?['id'] as String?;
      _seedCompareSelections();
      _syncTabController(
        forceIndex: _takeInitialTabIndex(),
      );
      _pendingInitialTab = null;
    } else if (_caseId != null) {
      if (initialArgData != null) {
        _caseData = initialArgData;
        _seedCompareSelections();
        _syncTabController(
          forceIndex: _takeInitialTabIndex(),
        );
      }
      _loadCase();
    }
  }

  bool _familyTabShown = false;

  /// The tab a case opens on: calculations when asked for, else the family tree
  /// for a family case (once, so reloads don't yank the user back to it).
  int? _takeInitialTabIndex() {
    if (_pendingInitialTab == 'calculations') return 7;
    if (_familyTabShown || _caseData?['category'] != 'family') return null;
    _familyTabShown = true;
    return 5;
  }

  /// "Add existing chart…": link a chart from any case into this one.
  Future<void> _addExistingChart() async {
    if (_caseId == null) return;
    final up = await showAddExistingChartSheet(context,
        caseId: _caseId!,
        caseTitle: '${_caseData?['title'] ?? ''}',
        currentCharts: _charts);
    if (up != null && mounted) setState(() => _caseData = up);
  }

  /// Takes a linked chart out of this case; its home case keeps it.
  void _unlinkChart(Map<String, dynamic> ch) {
    final l10n = l10nOf(context);
    try {
      final up = ParabolaBridge().unlinkChartFromCase(caseId: _caseId!, chartId: '${ch['id']}');
      setState(() => _caseData = up);
      final msg = l10n.chartLinkRemoved('${ch['label'] ?? ''}');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
      announceForAccessibility(context, msg);
    } on StateError catch (e) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  List<Map<String, dynamic>> _caseList(String key) =>
      ((_caseData?[key] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  List<Map<String, dynamic>> get _charts => _caseList('charts');
  List<Map<String, dynamic>> get _notes => _caseList('notes');
  List<Map<String, dynamic>> get _zrPages => _caseList('zrPages');
  List<Map<String, dynamic>> get _media => _caseList('media');
  List<Map<String, dynamic>> get _calculations => _caseList('calculations');

  Map<String, dynamic>? get _primaryChart {
    final charts = _charts;
    if (charts.isEmpty) return null;
    final pid = _caseData?['primaryChartId'] as String?;
    if (pid != null) {
      for (final c in charts) {
        if (c['id'] == pid) return c;
      }
    }
    return charts.first;
  }

  Future<void> _loadCase() async {
    if (_caseId == null) return;
    if (!ParabolaBridge.isAvailable) {
      if (_caseData == null) {
        setState(() {
          _error = l10nOf(context).caseWsNativeUnavailable;
        });
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final loaded = ParabolaBridge().getCase(_caseId!);
    if (!mounted) return;
    if (loaded == null) {
      setState(() {
        _loading = false;
        _error = l10nOf(context).caseWsLoadFailed('$_caseId');
      });
      return;
    }

    setState(() {
      _caseData = loaded;
      _loading = false;
      _seedCompareSelections();
      _syncTabController(
        forceIndex: _takeInitialTabIndex(),
      );
      _pendingInitialTab = null;
    });
    if (_comparison == null && _compareIdA != null && _compareIdB != null) {
      _runComparison();
    }
    final openId = _pendingOpenChartId;
    if (openId != null) {
      _pendingOpenChartId = null;
      final jd = _pendingTransitJd;
      _pendingTransitJd = null;
      final ch = _charts.where((c) => c['id'] == openId).firstOrNull;
      if (ch != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          jd == null ? _openChart(ch) : _openTransitMoment(ch, jd);
        });
      }
    }
  }

  /// The person's chart with transits at [jd], in a new unsaved tab of this
  /// case: it stays transient unless the user saves it.
  void _openTransitMoment(Map<String, dynamic> ch, double jd) {
    final when = jdToUtcDateTime(jd).toLocal();
    final date = '${when.year}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')}';
    final args = Map<String, dynamic>.from(_chartToViewArgs(ch))
      ..remove('chartId')
      ..['transitFocusJd'] = jd
      ..['showTransits'] = true;
    final tab = CaseTabSessionManager.instance.openOrFocusTab(
      caseId: _caseId,
      caseTitle: _caseData?['title'] as String?,
      chartArgs: args,
      label: '${_displayChartTitle(ch)} · transits $date',
      derivedFromChartId: ch['id'] as String?,
      isSaved: false,
      forceNewTab: true,
    );
    Navigator.pushNamed(
      context,
      '/tabbed_charts',
      arguments: {
        if (_caseId != null) 'caseId': _caseId,
        if (_caseData?['title'] != null) 'caseTitle': _caseData!['title'],
        'focusTabId': tab.tabId,
      },
    ).then((_) {
      if (mounted) _loadCase();
    });
  }

  void _seedCompareSelections() {
    final charts = _charts;
    if (charts.isEmpty) return;
    final ids = charts.map((c) => c['id'] as String).toList();
    if (_compareIdA == null || !ids.contains(_compareIdA)) {
      _compareIdA = (_primaryChart?['id'] as String?) ?? ids.first;
    }
    if (_compareIdB == null ||
        (_compareIdB != _liveSkyCompareId && !ids.contains(_compareIdB))) {
      _compareIdB = ids.length >= 2
          ? ids.firstWhere((id) => id != _compareIdA, orElse: () => ids[1])
          : _liveSkyCompareId;
    }
    _compareSelectedIds.removeWhere((id) => !ids.contains(id));
    if (_compareSelectedIds.isEmpty) {
      for (final ch in charts.take(2)) {
        final cid = ch['id'] as String?;
        if (cid != null && !_compareSelectedIds.contains(cid)) {
          _compareSelectedIds.add(cid);
        }
      }
    }
    _syncCompareTimeline();
  }

  void _onCompareTimelineChanged() {
    if (_compareTimeline?.isScrubbing == true) {
      _compareTimelineScrubbed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _confirmAndSoftDelete({
    required String kind,
    required String itemId,
    required String itemLabel,
    required String title,
    required String message,
    required Map<String, dynamic>? Function() performDelete,
  }) async {
    if (_caseId == null || !ParabolaBridge.isAvailable) return;
    final confirmed = await confirmDestructiveAction(
      context,
      title: title,
      message: message,
      confirmLabel: l10nOf(context).caseWsMoveToBin,
    );
    if (!confirmed || !mounted) return;

    final updated = performDelete();
    if (updated == null) return;
    setState(() => _caseData = updated);

    String? trashId;
    try {
      for (final entry in ParabolaBridge().listTrash()) {
        if (entry['caseId'] == _caseId &&
            entry['kind'] == kind &&
            entry['itemId'] == itemId) {
          trashId = entry['trashId'] as String?;
          break;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    final caseId = _caseId!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10nOf(context).caseWsMovedToBin(itemLabel)),
        action: trashId == null
            ? null
            : SnackBarAction(
                label: l10nOf(context).caseWsUndo,
                onPressed: () {
                  try {
                    ParabolaBridge().restoreTrashItem(trashId!);
                    final reloaded = ParabolaBridge().getCase(caseId);
                    if (reloaded != null && mounted) {
                      setState(() => _caseData = reloaded);
                    }
                  } catch (_) {}
                },
              ),
      ),
    );
  }

  double _approxChartJd(Map<String, dynamic> ch) {
    final explicit = (ch['jdUt'] as num?)?.toDouble();
    if (explicit != null) return explicit;
    final y = (ch['year'] as num?)?.toInt() ?? 2000;
    final m = (ch['month'] as num?)?.toInt() ?? 1;
    final d = (ch['day'] as num?)?.toInt() ?? 1;
    final utc = DateTime.utc(y.clamp(-4000, 4000), m.clamp(1, 12), d.clamp(1, 28), 12);
    return utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
  }

  List<TimelineReferenceChartModel> _selectedReferenceCharts() {
    final charts = _charts;
    if (charts.isEmpty) return const [];
    final pickedIds = _compareSelectedIds.isNotEmpty
        ? _compareSelectedIds
        : [
            ?_compareIdA,
            if (_compareIdB != null && _compareIdB != _liveSkyCompareId)
              _compareIdB!,
          ];
    final refs = <TimelineReferenceChartModel>[];
    for (final cid in pickedIds.take(4)) {
      final ch = charts.cast<Map<String, dynamic>?>().firstWhere(
            (c) => c?['id'] == cid,
            orElse: () => null,
          );
      if (ch == null) continue;
      final hasLoc = ch['locationKnown'] == true &&
          ch['lat'] != null &&
          ch['lon'] != null;
      refs.add(
        TimelineReferenceChartModel(
          id: cid,
          label: (ch['label'] as String?) ?? 'Chart',
          jdUt: _approxChartJd(ch),
          hasLocation: hasLoc && (ch['hasHouses'] != false),
          lat: (ch['lat'] as num?)?.toDouble() ?? 51.4779,
          lon: (ch['lon'] as num?)?.toDouble() ?? -0.0015,
          hsys: (ch['hsys'] as String?) ?? 'W',
        ),
      );
    }
    return refs;
  }

  void _syncCompareTimeline({bool forceImmediate = false}) {
    final refs = _selectedReferenceCharts();
    if (refs.isEmpty) return;
    final primaryRef = refs.first;
    final nowJd = nowUtcJd();
    late final TimelineSpecModel spec;
    late final double initialJd;

    switch (_compareSpanCode) {
      case '1Y':
        final half = 365.25 / 2.0;
        initialJd = (_compareTimeline?.currentJd ?? nowJd)
            .clamp(kDe441MinJd, kDe441MaxJd);
        spec = TimelineSpecModel(
          title: 'Case 1Y Transit Window',
          jdStartUt: (initialJd - half).clamp(kDe441MinJd, kDe441MaxJd - 30.0),
          jdEndUt: (initialJd + half).clamp(kDe441MinJd + 30.0, kDe441MaxJd),
          hasLocation: primaryRef.hasLocation,
          lat: primaryRef.lat,
          lon: primaryRef.lon,
          hsys: primaryRef.hsys,
          referenceJdUt: primaryRef.jdUt,
          referenceCharts: refs,
          activityMode: 'transits',
          keyframeCount: 161,
        );
        break;
      case '10Y':
        final half = 3652.5 / 2.0;
        initialJd = (_compareTimeline?.currentJd ?? nowJd)
            .clamp(kDe441MinJd, kDe441MaxJd);
        spec = TimelineSpecModel(
          title: 'Case 10Y Transit Window',
          jdStartUt: (initialJd - half).clamp(kDe441MinJd, kDe441MaxJd - 365.25),
          jdEndUt: (initialJd + half).clamp(kDe441MinJd + 365.25, kDe441MaxJd),
          hasLocation: primaryRef.hasLocation,
          lat: primaryRef.lat,
          lon: primaryRef.lon,
          hsys: primaryRef.hsys,
          referenceJdUt: primaryRef.jdUt,
          referenceCharts: refs,
          activityMode: 'transits',
          keyframeCount: 161,
        );
        break;
      case '30Y':
        final half = (30.0 * 365.25) / 2.0;
        initialJd = (_compareTimeline?.currentJd ?? nowJd)
            .clamp(kDe441MinJd, kDe441MaxJd);
        spec = TimelineSpecModel(
          title: 'Case 30Y Saturn-Cycle Window',
          jdStartUt: (initialJd - half).clamp(kDe441MinJd, kDe441MaxJd - 365.25),
          jdEndUt: (initialJd + half).clamp(kDe441MinJd + 365.25, kDe441MaxJd),
          hasLocation: primaryRef.hasLocation,
          lat: primaryRef.lat,
          lon: primaryRef.lon,
          hsys: primaryRef.hsys,
          referenceJdUt: primaryRef.jdUt,
          referenceCharts: refs,
          activityMode: 'transits',
          keyframeCount: 177,
        );
        break;
      case 'FULL':
        initialJd = (_compareTimeline?.currentJd ?? primaryRef.jdUt)
            .clamp(kDe441MinJd, kDe441MaxJd);
        spec = TimelineSpecModel(
          title: 'Full DE441 Ephemeris (~30,000 Years)',
          jdStartUt: kDe441MinJd,
          jdEndUt: kDe441MaxJd,
          hasLocation: primaryRef.hasLocation,
          lat: primaryRef.lat,
          lon: primaryRef.lon,
          hsys: primaryRef.hsys,
          referenceJdUt: primaryRef.jdUt,
          referenceCharts: refs,
          activityMode: 'transits',
          keyframeCount: 209,
        );
        break;
      case 'LIFE':
      default:
        final smart = buildSmartChartTimelineSpec(
          baseJdUt: primaryRef.jdUt,
          chartType: 'natal',
          caseCategory: (_caseData?['category'] as String?) ?? 'person',
          hasLocation: primaryRef.hasLocation,
          hasHouses: primaryRef.hasLocation,
          caseId: _caseId,
          lat: primaryRef.lat,
          lon: primaryRef.lon,
          hsys: primaryRef.hsys,
          lifeSpanYears: _compareLifeYears,
          referenceCharts: refs,
          label: primaryRef.label,
        );
        spec = smart.spec;
        initialJd = smart.initialJd;
        break;
    }

    var ctrl = _compareTimeline;
    if (ctrl == null) {
      ctrl = TimelineController(initialSpec: spec, initialJd: initialJd);
      ctrl.addListener(_onCompareTimelineChanged);
      _compareTimeline = ctrl;
    }
    final activeCtrl = ctrl;
    if (forceImmediate) {
      activeCtrl.loadSpec(spec, initialJd: initialJd);
    } else {
      Future.microtask(() {
        if (!mounted || _compareTimeline != activeCtrl) return;
        activeCtrl.loadSpec(spec, initialJd: initialJd);
      });
    }
  }

  Map<String, dynamic> _chartRecordToQuery(Map<String, dynamic> ch) =>
      chartRecordToSparseQuery(ch);

  Map<String, dynamic> _liveSkyQuery() {
    final now = DateTime.now().toUtc();
    return {
      'year': now.year,
      'month': now.month,
      'day': now.day,
      'timeType': 'EXACT',
      'timeStr':
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
      'timezone': 'UTC',
      'hsys': 'W',
      'bodyIds': List<int>.from(kPlanetIds),
    };
  }

  Future<void> _runComparison() async {
    if (_compareIdA == null || _compareIdB == null) return;
    if (!ParabolaBridge.isAvailable) return;

    Map<String, dynamic>? findChart(String id) {
      if (id == _liveSkyCompareId) return null;
      for (final c in _charts) {
        if (c['id'] == id) return c;
      }
      return null;
    }

    final cA = findChart(_compareIdA!);
    final cB = findChart(_compareIdB!);
    final qA = cA != null ? _chartRecordToQuery(cA) : _liveSkyQuery();
    final qB = cB != null ? _chartRecordToQuery(cB) : _liveSkyQuery();

    setState(() {
      _comparing = true;
      _compareTimelineScrubbed = false;
    });
    final res = ParabolaBridge().compareCharts(queryA: qA, queryB: qB);
    if (!mounted) return;
    setState(() {
      _comparison = res;
      _comparing = false;
    });
  }

  /// The family tab prints the tree; every other tab offers the whole case,
  /// part by part.
  Future<PrintJob?> _printJob(AppLocalizations l) async {
    final data = _caseData, id = _caseId;
    if (data == null || id == null) return null;
    return _tabController.index == _familyTabIndex
        ? familyTreeJob(l, data, id)
        : caseJob(l, data, id);
  }

  static const _familyTabIndex = 5;

  String _displayChartTitle(Map<String, dynamic> ch) {
    final caseTitle = (_caseData?['title'] as String?)?.trim() ?? '';
    final chLabel = (ch['label'] as String?)?.trim() ?? 'Chart';
    if (caseTitle.isEmpty || caseTitle.toLowerCase() == chLabel.toLowerCase()) {
      return chLabel;
    }
    return '$caseTitle — $chLabel';
  }

  Map<String, dynamic> _chartToViewArgs(Map<String, dynamic> ch) {
    final hasLoc = ch['locationKnown'] == true &&
        ch['lat'] != null &&
        ch['lon'] != null;
    final displayTitle = _displayChartTitle(ch);
    return {
      'label': displayTitle,
      'name': displayTitle,
      'chartTitle': displayTitle,
      'type': ch['role'] ?? 'natal',
      'pronouns': ch['pronouns'] ?? _caseData?['subjectPronouns'],
      'date': ch['dateDisplay'] ?? '',
      'time': ch['timeStr'] ?? ch['timeType'] ?? '',
      'time_type': ch['timeType'] ?? 'EXACT',
      'timeType': ch['timeType'] ?? 'EXACT',
      'datePrecision': ch['datePrecision'] ?? 'exact_date',
      'year': (ch['year'] as num?)?.toInt() ?? 2000,
      if (ch['month'] != null) 'month': (ch['month'] as num).toInt(),
      if (ch['day'] != null) 'day': (ch['day'] as num).toInt(),
      'location': hasLoc
          ? (ch['locationName'] ?? 'Custom Location')
          : 'Unknown Location (Houseless)',
      'hasLocation': hasLoc,
      'locationKnown': hasLoc,
      'hasHouses': ch['hasHouses'] ?? true,
      'timezone': ch['timezone'] ?? 'UTC',
      'lat': (ch['lat'] as num?)?.toDouble() ?? 0.0,
      'lon': (ch['lon'] as num?)?.toDouble() ?? 0.0,
      'jd_ut': (ch['jdUt'] as num?)?.toDouble() ?? 2451545.0,
      'hsys': ch['hsys'] ?? 'W',
      if (ch['siderealAyanamsa'] != null)
        'siderealAyanamsa': (ch['siderealAyanamsa'] as num).toInt(),
      if (ch['zodiacMode'] != null) 'zodiacMode': ch['zodiacMode'],
      'sparseQuery': _chartRecordToQuery(ch),
      'caseId': _caseId,
      'chartId': ch['id'],
      'caseTitle': _caseData?['title'],
      'caseCategory': _caseData?['category'] ?? 'person',
      'subjectDesignation': ch['subjectDesignation'] ?? 'personal',
      if (ch['alertsOptIn'] != null) 'alertsOptIn': ch['alertsOptIn'],
      if (ch['contactInfo'] is Map) 'contactInfo': ch['contactInfo'],
      if (ch['receivedSettings'] is Map)
        'receivedSettings': ch['receivedSettings'],
      if (ch['settingsSourceLabel'] is String)
        'settingsSourceLabel': ch['settingsSourceLabel'],
      if (ch['preferUserDefaults'] is bool)
        'preferUserDefaults': ch['preferUserDefaults'],
    };
  }

  void _openChart(Map<String, dynamic> ch) {
    if (ch['datePrecision'] == 'year_only') {
      _openYearBreakdown(ch);
      return;
    }
    _openTabbedCharts(ch);
  }

  void _openTabbedCharts(Map<String, dynamic> ch) {
    final tab = CaseTabSessionManager.instance.openOrFocusTab(
      caseId: _caseId,
      caseTitle: _caseData?['title'] as String?,
      chartArgs: _chartToViewArgs(ch),
      chartId: ch['id'] as String?,
      label: _displayChartTitle(ch),
      isSaved: true,
    );
    Navigator.pushNamed(
      context,
      '/tabbed_charts',
      arguments: {
        if (_caseId != null) 'caseId': _caseId,
        if (_caseData?['title'] != null) 'caseTitle': _caseData!['title'],
        'focusTabId': tab.tabId,
      },
    ).then((_) {
      if (mounted) _loadCase();
    });
  }

  void _openYearBreakdown(Map<String, dynamic> ch) {
    Navigator.pushNamed(
      context,
      '/year_ephemeris',
      arguments: {
        'year': (ch['year'] as num?)?.toInt() ?? DateTime.now().year,
        if (ch['locationKnown'] == true) 'locationName': ch['locationName'],
        if (ch['locationKnown'] == true && ch['lat'] != null)
          'lat': (ch['lat'] as num).toDouble(),
        if (ch['locationKnown'] == true && ch['lon'] != null)
          'lon': (ch['lon'] as num).toDouble(),
        if (ch['siderealAyanamsa'] != null)
          'siderealAyanamsa': (ch['siderealAyanamsa'] as num).toInt(),
        'caseId': _caseId,
        'caseTitle': _caseData?['title'],
      },
    );
  }

  Widget _chartActionButton({
    Key? key,
    required IconData icon,
    required String label,
    Color? foregroundColor,
    Color? borderColor,
    required VoidCallback? onPressed,
  }) =>
      OutlinedButton.icon(
        key: key,
        onPressed: onPressed,
        icon: Icon(icon, size: 15),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: foregroundColor ?? AppTheme.text,
          side: BorderSide(color: borderColor ?? AppTheme.border),
          visualDensity: AppDensity.compact,
        ),
      );

  Widget _itemSecurityIconButton({
    required String scopeKind,
    required String itemId,
    required String label,
    required bool isEncrypted,
    required bool isLocked,
    required String encryptTooltip,
    required String manageTooltip,
    Color? iconColor,
    double size = 19,
    bool compact = true,
  }) =>
      IconButton(
        visualDensity: compact ? AppDensity.compact : null,
        tooltip: isEncrypted ? manageTooltip : encryptTooltip,
        icon: Icon(
          isEncrypted
              ? PIcons.enhanced_encryption_rounded
              : PIcons.lock_outline_rounded,
          color: iconColor ?? (isEncrypted ? AppTheme.success : AppTheme.textMuted),
          size: size,
        ),
        onPressed: _caseId == null
            ? null
            : () => _showItemSecurityDialog(
                  scopeKind: scopeKind,
                  caseId: _caseId!,
                  itemId: itemId,
                  label: label,
                  isEncrypted: isEncrypted,
                  isLocked: isLocked,
                ),
      );

  void _openPlanetarium([Map<String, dynamic>? chart]) {
    final c = chart ?? _primaryChart;
    final hasLoc = c != null &&
        c['locationKnown'] == true &&
        c['lat'] != null &&
        c['lon'] != null;
    Navigator.pushNamed(
      context,
      '/planetarium',
      arguments: {
        if (c != null && c['jdUt'] != null)
          'jdUt': (c['jdUt'] as num).toDouble(),
        if (hasLoc) 'lat': (c['lat'] as num).toDouble(),
        if (hasLoc) 'lon': (c['lon'] as num).toDouble(),
        if (hasLoc && c['locationName'] != null)
          'locationName': c['locationName'],
        'label': c != null
            ? '${_caseData?['title'] ?? 'Case'} — ${c['label']}'
            : (_caseData?['title'] as String?) ?? 'Sky View',
        // Lets the planetarium switch and wind between this case's charts.
        'caseCharts': _charts,
        if (c?['id'] != null) 'chartId': c!['id'],
        if (_caseData?['title'] != null) 'caseTitle': _caseData!['title'],
      },
    );
  }

  Future<void> _addChartToCase() async {
    if (_caseId == null) return;
    final recentLoc = UserLocationService.mostRecentChartLocationInCase(_charts);
    final res = await Navigator.pushNamed(
      context,
      '/create_case',
      arguments: {
        'caseId': _caseId,
        'caseTitle': _caseData?['title'] ?? 'Case',
        'caseRecentLocation': ?recentLoc,
      },
    );
    if (res != null) {
      await _loadCase();
    }
  }

  Future<void> _editChartInCase(Map<String, dynamic> chart) async {
    if (_caseId == null) return;
    final res = await Navigator.pushNamed(
      context,
      '/create_case',
      arguments: buildEditChartRouteArgs(
        caseId: _caseId!,
        caseTitle: _caseData?['title'] as String?,
        chartRecord: chart,
      ),
    );
    if (res != null && mounted) {
      await _loadCase();
    }
  }

  Future<void> _editMetadataDialog() async {
    if (_caseId == null || _caseData == null) return;
    final titleCtrl =
        TextEditingController(text: (_caseData?['title'] as String?) ?? '');
    final summaryCtrl =
        TextEditingController(text: (_caseData?['summary'] as String?) ?? '');
    final tagsCtrl = TextEditingController(
      text: ((_caseData?['tags'] as List?) ?? const []).join(', '),
    );
    var category = (_caseData?['category'] as String?) ?? 'person';
    final categories = [for (final (id, _) in kCaseCategories) id];
    // Keep an unknown stored value selectable instead of silently resetting it.
    if (!categories.contains(category)) categories.add(category);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(l10nOf(context).caseEditMetadataButton,
              style: TextStyle(color: AppTheme.text, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: TextStyle(color: AppTheme.text),
                  decoration: InputDecoration(labelText: l10nOf(context).caseWsCaseTitleLabel),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  isExpanded: true,
                  dropdownColor: AppTheme.surfaceHighlight,
                  style: TextStyle(color: AppTheme.text),
                  decoration: InputDecoration(labelText: l10nOf(context).caseWsCategoryLabel),
                  items: categories
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Text(c.toUpperCase(),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => category = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tagsCtrl,
                  style: TextStyle(color: AppTheme.text),
                  decoration: InputDecoration(
                    labelText: l10nOf(context).caseWsTagsLabel,
                    hintText: l10nOf(context).caseWsTagsHint,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: summaryCtrl,
                  maxLines: 3,
                  style: TextStyle(color: AppTheme.text),
                  decoration: InputDecoration(
                    labelText: l10nOf(context).caseWsSummaryLabel,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10nOf(context).actionCancel,
                  style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10nOf(context).actionSave),
            ),
          ],
        ),
      ),
    );

    final nextTitle = titleCtrl.text.trim();
    final nextSummary = summaryCtrl.text.trim();
    final nextTags = tagsCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    titleCtrl.dispose();
    summaryCtrl.dispose();
    tagsCtrl.dispose();

    if (saved == true && nextTitle.isNotEmpty && ParabolaBridge.isAvailable) {
      final updated = ParabolaBridge().updateCaseMeta(
        caseId: _caseId!,
        title: nextTitle,
        category: category,
        summary: nextSummary,
        tags: nextTags,
      );
      if (updated != null && mounted) {
        setState(() => _caseData = updated);
      }
    }
  }

  /// A dated journal entry that opens with the sky at the moment of writing: the
  /// Sun, Moon and phase, and any station, ingress or lunation within a day.
  Future<void> _openJournalEntry() async {
    if (_caseId == null) return;
    final now = DateTime.now();
    final lines = <String>[];
    if (ParabolaBridge.isAvailable) {
      final r = ParabolaBridge().dispatchIntent('GetCurrentSky');
      final sky = r is Map && r['CurrentSky'] is Map ? (r['CurrentSky'] as Map)['summary'] : null;
      if (sky != null) lines.add('> Sky as I write: $sky');
      final jd = julianDay(now.toUtc());
      try {
        final ev = await ParabolaBridge().getSkyEvents(jdStart: jd - 1, jdEnd: jd + 1);
        lines.addAll(ev.map((e) => '> ${formatJdDate((e['jdUt'] as num).toDouble())}: ${e['label']}'));
      } on StateError {
        // The entry still opens without today's events.
      }
    }
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
    if (!mounted) return;
    await _openNoteDialog({
      'title': 'Journal · $stamp',
      'content': lines.isEmpty ? '' : '${lines.join('\n')}\n\n',
    });
  }

  /// Opens a note as a full document (Markdown, live preview, chart and sheet embeds).
  Future<void> _openNoteDialog([Map<String, dynamic>? existing]) async {
    if (_caseId == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CaseDocumentEditor(
        caseId: _caseId!,
        note: existing,
        charts: _caseList('charts'),
        sheets: _caseList('sheets'),
        notes: _notes,
        onCaseChanged: (c) {
          if (mounted) setState(() => _caseData = c);
        },
      ),
    ));
  }

  Future<void> _attachMediaDialog() async {
    if (_caseId == null) return;
    final pathCtrl = TextEditingController();
    final captionCtrl = TextEditingController();
    final pickedFiles = <PickedMediaFile>[];
    String? localErr;
    bool showManualPath = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(l10nOf(context).caseWsAttachMediaTitle,
              style: TextStyle(color: AppTheme.text, fontSize: 16)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton.icon(
                    onPressed: () async {
                      final selected = await ParabolaPlatformService.instance
                          .pickMediaFiles(allowMultiple: true);
                      if (selected.isEmpty) return;
                      setDialogState(() {
                        localErr = null;
                        for (final f in selected) {
                          if (!pickedFiles.any((e) => e.path == f.path)) {
                            pickedFiles.add(f);
                          }
                        }
                      });
                    },
                    icon: const Icon(PIcons.folder_open_rounded, size: 18),
                    label: Text(l10nOf(context).caseWsChooseFiles),
                  ),
                  if (pickedFiles.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final f in pickedFiles)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceHighlight,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Icon(PIcons.insert_drive_file_outlined,
                                size: 16, color: AppTheme.secondary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    f.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    '${(f.sizeBytes / 1024.0).toStringAsFixed(1)} KB',
                                    style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 10),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: l10nOf(context).caseWsRemoveAttachment,
                              visualDensity: AppDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              icon: Icon(PIcons.close_rounded,
                                  size: 16, color: AppTheme.textMuted),
                              onPressed: () {
                                setDialogState(() => pickedFiles.remove(f));
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: captionCtrl,
                    style: TextStyle(color: AppTheme.text, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: l10nOf(context).caseWsCaptionLabel,
                      hintText: l10nOf(context).caseWsCaptionHint,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: AppDensity.compact,
                      ),
                      onPressed: () => setDialogState(
                          () => showManualPath = !showManualPath),
                      child: Text(
                        showManualPath
                            ? l10nOf(context).caseWsHideManualPath
                            : l10nOf(context).caseWsShowManualPath,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 11),
                      ),
                    ),
                  ),
                  if (showManualPath)
                    TextField(
                      controller: pathCtrl,
                      style:
                          TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: l10nOf(context).caseWsSourcePathLabel,
                        hintText: '/path/to/chart_scan.png',
                      ),
                    ),
                  if (localErr != null) ...[
                    const SizedBox(height: 8),
                    Text(localErr!,
                        style: TextStyle(
                            color: AppTheme.error, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10nOf(context).actionCancel,
                  style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              onPressed: () {
                final manual = pathCtrl.text.trim();
                if (pickedFiles.isEmpty) {
                  if (manual.isEmpty) {
                    setDialogState(
                        () => localErr = l10nOf(context).caseWsSelectFileOrPath);
                    return;
                  }
                  if (!File(manual).existsSync()) {
                    setDialogState(
                        () => localErr = l10nOf(context).caseWsFileMissing);
                    return;
                  }
                }
                Navigator.pop(ctx, true);
              },
              child: Text(l10nOf(context).caseWsAttach),
            ),
          ],
        ),
      ),
    );

    final src = pathCtrl.text.trim();
    final cap = captionCtrl.text.trim();
    pathCtrl.dispose();
    captionCtrl.dispose();

    if (ok == true && ParabolaBridge.isAvailable) {
      Map<String, dynamic>? latest;
      if (pickedFiles.isNotEmpty) {
        for (final f in pickedFiles) {
          latest = ParabolaBridge().attachCaseMedia(
            caseId: _caseId!,
            sourcePath: f.path,
            caption: cap,
            displayName: f.name,
          );
          await ParabolaPlatformService.instance.safeDeleteTempFile(f);
        }
      } else if (src.isNotEmpty) {
        latest = ParabolaBridge().attachCaseMedia(
          caseId: _caseId!,
          sourcePath: src,
          caption: cap,
        );
      }
      if (latest != null && mounted) {
        setState(() => _caseData = latest);
      }
    } else {
      for (final f in pickedFiles) {
        await ParabolaPlatformService.instance.safeDeleteTempFile(f);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PrintScope(job: _printJob, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final title = (_caseData?['title'] as String?) ?? 'CASE WORKSPACE';

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(
          title,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          const LanguageQuickToggleButton(),
          // Phones have no room for it here; it is in the menu on every screen.
          if (_caseData != null && _caseId != null && MediaQuery.sizeOf(context).width >= 600)
            IconButton(
              key: const Key('case_print_btn'),
              tooltip: l10nOf(context).printAction,
              icon: Icon(PIcons.print_rounded, color: AppTheme.secondary, size: 18),
              onPressed: () => showPrintSheet(context, _printJob),
            ),
          IconButton(
            tooltip: l10nOf(context).caseWsOpenPlanetarium,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.padded,
              minimumSize: Size.square(40),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(PIcons.auto_awesome_rounded,
                color: AppTheme.secondary, size: 19),
            onPressed: _primaryChart == null && !ParabolaBridge.isAvailable
                ? null
                : () => _openPlanetarium(),
          ),
          if (ParabolaPlatformService.instance.supportsMultiWindow &&
              AppThemeController.instance.multiWindowEnabled)
            IconButton(
              key: const Key('case_popout_window_btn'),
              tooltip: l10nOf(context).caseWsOpenNewWindow,
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: Size.square(40),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(PIcons.open_in_new_rounded,
                  color: AppTheme.secondary, size: 18),
              onPressed: () {
                ParabolaPlatformService.instance.openNewDesktopWindow(
                  route: '/case_workspace',
                  title: title,
                  caseId: _caseId,
                  args: {'caseId': _caseId},
                );
              },
            ),
          PopupMenuButton<String>(
            key: const Key('workspace_more_menu_btn'),
            tooltip: l10nOf(context).caseWsShareMenuTooltip,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            color: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppTheme.border),
            ),
            icon: Icon(PIcons.qr_code_2_rounded,
                color: AppTheme.secondary, size: 20),
            onSelected: (v) async {
              if (v == 'share_case' && _caseId != null) {
                final primary = _primaryChart ?? (_charts.isNotEmpty ? _charts.first : null);
                await showQrShareSheet(
                  context,
                  caseId: _caseId,
                  fallbackTitle: title,
                  stickerContext: primary != null
                      ? {
                          ...primary,
                          'title': _displayChartTitle(primary),
                          'hasLocation': primary['locationKnown'] == true &&
                              primary['lat'] != null &&
                              primary['lon'] != null,
                        }
                      : null,
                );
              } else if (v == 'import_qr' && _caseId != null) {
                final updated = await showQrImportSheet(
                  context,
                  targetCaseId: _caseId,
                  targetCaseTitle: title,
                );
                if (updated != null && mounted) {
                  setState(() => _caseData = updated);
                }
              } else if (v == 'make_post') {
                await Navigator.pushNamed(context, '/media_studio',
                    arguments: {
                      if (_primaryChart?['id'] != null)
                        'chartId': _primaryChart!['id'],
                    });
              } else if (v == 'case_alerts' && _caseId != null) {
                await showCaseAlertsSheet(context,
                    caseId: _caseId!, caseTitle: title);
              } else if (v == 'cast') {
                final primary = _primaryChart;
                if (primary != null) {
                  CastSessionService.instance.loadCaseChartOnStage(
                    caseId: _caseId,
                    caseTitle: title,
                    chart: primary,
                  );
                }
                await showCastConnectSheet(context);
              } else if (v == 'wallpaper') {
                await showChartWallpaperSheet(context);
              } else if (v == 'lenses') {
                await showTraditionLensesSheet(context);
              } else if (v == 'print') {
                await showPrintSheet(context, _printJob);
              } else if (v == 'export_send_case' && _caseId != null) {
                await showExportAndSendSheet(
                  context,
                  printJob: (l) => caseJob(l, _caseData!, _caseId!),
                  artifactKind: 'case',
                  title: title,
                  caseId: _caseId,
                );
              } else if (v == 'import_contacts_vcf' && _caseId != null) {
                await _importContactIntoCaseFlow();
              } else if (v == 'case_security' && _caseId != null) {
                await _showItemSecurityDialog(
                  scopeKind: 'case',
                  caseId: _caseId!,
                  label: title,
                  isEncrypted: _caseData?['isEncrypted'] == true,
                  isLocked: _caseData?['isLocked'] == true,
                );
              } else if (v == 'mass_import' && _caseId != null) {
                await Navigator.pushNamed(
                  context,
                  '/mass_import',
                  arguments: {
                    'targetCaseId': _caseId,
                    'targetCaseTitle': title,
                  },
                );
                if (mounted) _loadCase();
              }
            },
            itemBuilder: (ctx) => [
              if (AppThemeController.instance
                  .workspacePreferences.showShareIcon)
                PopupMenuItem(
                  value: 'share_case',
                  child: Text(l10nOf(context).caseWsMenuShareCase),
                ),
              PopupMenuItem(
                key: const Key('workspace_menu_print'),
                value: 'print',
                child: Text(l10nOf(context).printAction),
              ),
              PopupMenuItem(
                key: const Key('workspace_menu_export_send'),
                value: 'export_send_case',
                child: Text(l10nOf(context).caseWsMenuExportCase),
              ),
              PopupMenuItem(
                value: 'import_qr',
                child: Text(l10nOf(context).caseWsMenuImportQr),
              ),
              PopupMenuItem(
                key: const Key('workspace_menu_mass_import'),
                value: 'mass_import',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(PIcons.auto_awesome_rounded,
                      color: AppTheme.primary),
                  title: Text(l10nOf(context).caseWsMenuMassImport,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                key: const Key('workspace_menu_make_post'),
                value: 'make_post',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(PIcons.auto_awesome_rounded,
                      color: AppTheme.primary),
                  title: Text(l10nOf(context).caseWsMenuMakePost,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              PopupMenuItem(
                key: const Key('workspace_menu_case_alerts'),
                value: 'case_alerts',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(PIcons.notifications_active_rounded,
                      color: AppTheme.primary),
                  title: Text(l10nOf(context).caseWsMenuAlerts,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              if (ParabolaFeatureGates.castingEnabled)
                PopupMenuItem(
                  key: const Key('workspace_menu_cast'),
                  value: 'cast',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(PIcons.cast_rounded, color: AppTheme.primary),
                    title: Text(l10nOf(context).caseWsMenuCast,
                        style: TextStyle(color: AppTheme.text)),
                  ),
                ),
              PopupMenuItem(
                key: const Key('workspace_menu_wallpaper'),
                value: 'wallpaper',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading:
                      Icon(PIcons.wallpaper_rounded, color: AppTheme.primary),
                  title: Text(l10nOf(context).caseWsMenuWallpaper,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              PopupMenuItem(
                key: const Key('workspace_menu_lenses'),
                value: 'lenses',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(PIcons.filter_alt_outlined,
                      color: AppTheme.secondary),
                  title: Text(l10nOf(context).caseWsMenuLenses,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                key: const Key('workspace_menu_import_contact'),
                value: 'import_contacts_vcf',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(PIcons.contacts_outlined, color: AppTheme.primary),
                  title: Text(l10nOf(context).caseWsMenuImportContact,
                      style: TextStyle(color: AppTheme.text)),
                ),
              ),
              PopupMenuItem(
                key: const Key('workspace_menu_case_security'),
                value: 'case_security',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _caseData?['isEncrypted'] == true
                        ? PIcons.enhanced_encryption_rounded
                        : PIcons.lock_outline_rounded,
                    color: _caseData?['isLocked'] == true
                        ? AppTheme.warning
                        : AppTheme.secondary,
                  ),
                  title: Text(
                    _caseData?['isEncrypted'] == true
                        ? (_caseData?['isLocked'] == true
                            ? l10nOf(context).caseWsMenuUnlockCase
                            : l10nOf(context).caseWsMenuManageEncryption)
                        : l10nOf(context).caseWsMenuEncryptCase,
                    style: TextStyle(color: AppTheme.text),
                  ),
                ),
              ),
            ],
          ),
          IconButton(
            tooltip: l10nOf(context).caseWsEditDetailsTooltip,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.padded,
              minimumSize: Size.square(40),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(PIcons.edit_outlined,
                color: AppTheme.textMuted, size: 19),
            onPressed: _editMetadataDialog,
          ),
          // The bar cannot grow: a long label ellipsizes, with the full text
          // in the tooltip and the semantics tree.
          Flexible(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Tooltip(
                message: l10nOf(context).caseWsAddChartButton,
                excludeFromSemantics: true,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: AppDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  ),
                  onPressed: _addChartToCase,
                  icon: Icon(PIcons.add_circle_outline_rounded,
                      size: 16, color: AppTheme.secondary),
                  label: Text(
                    l10nOf(context).caseWsAddChartButton,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: AppTheme.secondary,
          labelColor: AppTheme.secondary,
          unselectedLabelColor: AppTheme.textMuted,
          labelStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: '${l10nOf(context).caseWorkspaceChartsTab} (${_charts.length})'),
            Tab(text: l10nOf(context).caseWsTabCompare),
            Tab(text: l10nOf(context).caseWsTabNotes(_notes.length)),
            Tab(text: l10nOf(context).caseWsTabZr(_zrPages.length)),
            Tab(text: l10nOf(context).caseWsTabMedia(_media.length)),
            Tab(key: const Key('case_tab_family'), text: l10nOf(context).caseWsTabFamily),
            Tab(key: const Key('case_tab_sheets'), text: l10nOf(context).caseWsTabSheets(_caseList('sheets').length)),
            if (_showCalculationsTab)
              Tab(
                key: const Key('case_tab_calculations'),
                text: l10nOf(context).caseWsTabCalculations(_calculations.length),
              ),
          ],
        ),
      ),
      body: _loading && _caseData == null
          ? Center(
              child: CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary)),
            )
          : _error != null && _caseData == null
              ? Center(
                  child: Text(_error!,
                      style: TextStyle(color: AppTheme.error)),
                )
              : _caseData == null
                  ? _buildEmptyCasePicker(context)
                  : Column(
                  children: [
                    _buildCaseSummaryHeader(),
                    ListenableBuilder(
                      listenable: CaseTabSessionManager.instance,
                      builder: (context, _) {
                        final openTabs =
                            CaseTabSessionManager.instance.tabsFor(_caseId);
                        if (openTabs.isEmpty) return const SizedBox.shrink();
                        return Container(
                          key: const Key('case_open_tabs_strip'),
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppTheme.surface.withValues(alpha: 0.72),
                            border: Border(
                              bottom: BorderSide(color: AppTheme.border),
                            ),
                          ),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 5),
                            itemCount: openTabs.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, idx) {
                              final t = openTabs[idx];
                              return ActionChip(
                                visualDensity: AppDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                avatar: Icon(PIcons.tab_rounded,
                                    size: 13, color: AppTheme.primary),
                                label: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 150),
                                  child: Text(
                                    t.label,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                                onPressed: () {
                                  CaseTabSessionManager.instance
                                      .setActiveIndex(_caseId, idx);
                                  Navigator.pushNamed(
                                    context,
                                    '/tabbed_charts',
                                    arguments: {
                                      if (_caseId != null) 'caseId': _caseId,
                                      if (_caseData?['title'] != null)
                                        'caseTitle': _caseData!['title'],
                                      'focusTabId': t.tabId,
                                    },
                                  ).then((_) {
                                    if (mounted) _loadCase();
                                  });
                                },
                              );
                            },
                          ),
                        );
                      },
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildChartsTab(),
                          _buildCompareTab(),
                          _buildNotesTab(),
                          _buildZrPagesTab(),
                          _buildMediaTab(),
                          FamilyTreeView(
                            caseId: _caseId ?? '',
                            charts: _charts,
                            links: _caseList('familyLinks'),
                            onCaseChanged: (c) {
                              if (mounted) setState(() => _caseData = c);
                            },
                            onOpenChart: _openChart,
                            onPrint: () => showPrintSheet(context, _printJob),
                            onAddExisting: _addExistingChart,
                            onNewChart: _addChartToCase,
                          ),
                          CaseSheetsView(
                            caseId: _caseId ?? '',
                            sheets: _caseList('sheets'),
                            onCaseChanged: (c) {
                              if (mounted) setState(() => _caseData = c);
                            },
                          ),
                          if (_showCalculationsTab) _buildCalculationsTab(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildEmptyCasePicker(BuildContext context) {
    final cases = ParabolaBridge.isAvailable
        ? (() {
            try {
              return ParabolaBridge().listCases();
            } catch (_) {
              return const <Map<String, dynamic>>[];
            }
          })()
        : const <Map<String, dynamic>>[];

    return Center(
      key: const Key('case_workspace_empty_picker'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Heading first, button at the end; long translations or large
              // text move the button to the next line instead of overflowing.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(PIcons.folder_open_rounded,
                          color: AppTheme.primary, size: 22),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          l10nOf(context).casePickerHeading,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    key: const Key('case_workspace_create_new_btn'),
                    onPressed: () {
                      Navigator.pushNamed(context, '/create_case').then((_) {
                        if (mounted) setState(() {});
                      });
                    },
                    icon: const Icon(PIcons.add, size: 16),
                    label: Text(l10nOf(context).casePickerCreateNew),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10nOf(context).casePickerSubtitle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: cases.isEmpty
                    ? Center(
                        child: Text(
                          l10nOf(context).casePickerEmptyHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 13),
                        ),
                      )
                    : ListView.separated(
                        itemCount: cases.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final c = cases[idx];
                          final id = (c['id'] as String?) ?? '';
                          final title =
                              (c['title'] as String?) ?? 'Untitled Case';
                          final charts =
                              (c['charts'] as List?) ?? const [];
                          final category =
                              ((c['category'] as String?) ?? 'person')
                                  .toUpperCase();
                          return Card(
                            color: AppTheme.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: AppTheme.border),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                    AppTheme.primary.withValues(alpha: 0.16),
                                child: Icon(PIcons.work_outline_rounded,
                                    color: AppTheme.primary, size: 18),
                              ),
                              title: Text(
                                title,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                l10nOf(context).caseWsCategoryChartCount(category, charts.length),
                                style: TextStyle(
                                    color: AppTheme.textMuted, fontSize: 11.5),
                              ),
                              trailing: const Icon(PIcons.chevron_right_rounded),
                              onTap: id.isEmpty
                                  ? null
                                  : () {
                                      setState(() {
                                        _caseId = id;
                                      });
                                      _loadCase();
                                    },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaseSummaryHeader() {
    final category =
        ((_caseData?['category'] as String?) ?? 'person').toUpperCase();
    final pronouns = _caseData?['subjectPronouns'] as String?;
    final summary = (_caseData?['summary'] as String?) ?? '';
    final tags = ((_caseData?['tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.5)),
            ),
            child: Text(
              category,
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          if (pronouns != null && pronouns.isNotEmpty)
            Text(
              pronouns,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ...tags.map(
            (t) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHighlight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                '#$t',
                style:
                    TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ),
          ),
          if (summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.text, fontSize: 12),
              ),
            ),
          if (_caseData?['isEncrypted'] == true ||
              _caseData?['isLocked'] == true)
            ActionChip(
              key: const Key('workspace_case_lock_chip'),
              visualDensity: AppDensity.compact,
              avatar: Icon(
                _caseData?['isLocked'] == true
                    ? PIcons.lock_rounded
                    : PIcons.enhanced_encryption_rounded,
                size: 14,
                color: _caseData?['isLocked'] == true
                    ? AppTheme.warning
                    : AppTheme.success,
              ),
              label: Text(
                _caseData?['isLocked'] == true ? 'Locked Case' : 'Encrypted',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: _caseId == null
                  ? null
                  : () => _showItemSecurityDialog(
                        scopeKind: 'case',
                        caseId: _caseId!,
                        label: (_caseData?['title'] as String?) ?? 'Case',
                        isEncrypted: _caseData?['isEncrypted'] == true,
                        isLocked: _caseData?['isLocked'] == true,
                      ),
            ),
        ],
      ),
    );
  }

  Widget _buildChartsTab() {
    if (_caseData?['isLocked'] == true) {
      return _buildLockedPlaceholderCard(
        key: const Key('workspace_locked_case_card'),
        scopeKind: 'case',
        caseId: _caseId ?? '',
        title: l10nOf(context).caseWsLockedTitle('${_caseData?['title'] ?? l10nOf(context).caseWsThisCase}'),
        subtitle: l10nOf(context).caseWsLockedSubtitle,
      );
    }
    if (_charts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PIcons.folder_open_rounded,
                  color: AppTheme.textMuted, size: 42),
              const SizedBox(height: 12),
              Text(
                l10nOf(context).caseWsNoCharts,
                style: TextStyle(color: AppTheme.text, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                l10nOf(context).caseWsNoChartsHint,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _addChartToCase,
                icon: const Icon(PIcons.add_rounded, size: 18),
                label: Text(l10nOf(context).caseWsAddFirstChart),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('case_charts_add_existing_empty_btn'),
                onPressed: _addExistingChart,
                icon: const Icon(PIcons.link_rounded, size: 18),
                label: Text(l10nOf(context).chartLinkAddExisting),
              ),
            ],
          ),
        ),
      );
    }

    final primaryId = _caseData?['primaryChartId'] as String?;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10nOf(context).caseWsChartCount(_charts.length),
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_bulkSortMode && _bulkSelectedChartIds.isNotEmpty) ...[
                FilledButton.icon(
                  key: const Key('case_bulk_sort_apply_btn'),
                  onPressed: _caseId == null
                      ? null
                      : () {
                          final selected = _charts
                              .where((c) =>
                                  _bulkSelectedChartIds.contains(c['id']))
                              .toList();
                          if (selected.isEmpty) return;
                          showBulkSortChartsSheet(
                            context,
                            fromCaseId: _caseId!,
                            selectedCharts: selected,
                            onCompleted: () {
                              if (!mounted) return;
                              setState(() {
                                _bulkSortMode = false;
                                _bulkSelectedChartIds.clear();
                              });
                              _loadCase();
                            },
                          );
                        },
                  style: FilledButton.styleFrom(
                    visualDensity: AppDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(PIcons.drive_file_move_rounded, size: 15),
                  label: Text(l10nOf(context).caseWsMoveSelected(_bulkSelectedChartIds.length)),
                ),
                const SizedBox(width: 6),
              ],
              IconButton(
                key: const Key('case_charts_add_existing_btn'),
                tooltip: l10nOf(context).chartLinkAddExisting,
                visualDensity: AppDensity.compact,
                onPressed: _addExistingChart,
                icon: Icon(PIcons.link_rounded, size: 18, color: AppTheme.primary),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                key: const Key('case_charts_sort_mode_btn'),
                onPressed: () {
                  setState(() {
                    _bulkSortMode = !_bulkSortMode;
                    if (!_bulkSortMode) _bulkSelectedChartIds.clear();
                  });
                },
                style: OutlinedButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  foregroundColor:
                      _bulkSortMode ? AppTheme.primary : AppTheme.textMuted,
                ),
                icon: Icon(
                  _bulkSortMode
                      ? PIcons.check_rounded
                      : PIcons.checklist_rounded,
                  size: 15,
                ),
                label: Text(_bulkSortMode ? l10nOf(context).actionDone : l10nOf(context).caseWsBulkSort),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const Key('case_charts_list'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: _charts.length,
            itemBuilder: (context, idx) {
              final ch = _charts[idx];
              final cid = ch['id'] as String? ?? '';
              final label = ch['label'] as String? ?? 'Chart';
              final role = ((ch['role'] as String?) ?? 'natal').toUpperCase();
              final precision = (ch['datePrecision'] as String?) ?? 'exact_date';
              final dateDisp = ch['dateDisplay'] as String? ?? '';
              final timeType = (ch['timeType'] as String?) ?? 'EXACT';
              final timeStr = ch['timeStr'] as String?;
              final hasLoc = ch['locationKnown'] == true;
              final locName = ch['locationName'] as String?;
              final hasHouses = ch['hasHouses'] == true;
              final desig =
                  ((ch['subjectDesignation'] as String?) ?? 'personal')
                      .toLowerCase();
              final alertsOptIn = ch['alertsOptIn'] == true || desig == 'self';
              final contactMap =
                  (ch['contactInfo'] as Map?)?.cast<String, dynamic>();
              final contactInfo = contactMap != null
                  ? ChartContactInfo.fromJson(contactMap)
                  : null;
              final isChartEncrypted = ch['isEncrypted'] == true;
              final isChartLocked = ch['isLocked'] == true;
              final homeCaseId = chartHomeCaseId(ch, _caseId ?? '');
              final linkedFrom = ch['linkedFromCaseId'] == null
                  ? null
                  : '${ch['linkedFromCaseTitle'] ?? homeCaseId}';
              final isPrimary =
                  cid == primaryId || (primaryId == null && idx == 0);
              final isBulkChecked = _bulkSelectedChartIds.contains(cid);

              if (isChartLocked) {
                return _buildLockedItemCard(
                  cardKey: Key('locked_chart_card_$cid'),
                  buttonKey: Key('unlock_chart_btn_$cid'),
                  scopeKind: 'chart',
                  caseId: homeCaseId,
                  itemId: cid,
                  label: label,
                  title: label,
                  subtitle: linkedFrom != null
                      ? l10nOf(context).chartLinkedFrom(linkedFrom)
                      : l10nOf(context).caseWsEncryptedChartSubtitle,
                  buttonIcon: PIcons.lock_open_rounded,
                  margin: const EdgeInsets.only(bottom: 12),
                );
              }

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _bulkSortMode
                        ? () {
                            setState(() {
                              if (isBulkChecked) {
                                _bulkSelectedChartIds.remove(cid);
                              } else {
                                _bulkSelectedChartIds.add(cid);
                              }
                            });
                          }
                        : () => _openChart(ch),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isBulkChecked
                              ? AppTheme.primary
                              : isPrimary
                                  ? AppTheme.secondary.withValues(alpha: 0.55)
                                  : AppTheme.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (_bulkSortMode) ...[
                                Checkbox.adaptive(
                                  key: Key('bulk_select_chart_$cid'),
                                  visualDensity: AppDensity.compact,
                                  value: isBulkChecked,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _bulkSelectedChartIds.add(cid);
                                      } else {
                                        _bulkSelectedChartIds.remove(cid);
                                      }
                                    });
                                  },
                                ),
                              ],
                              IconButton(
                          tooltip: isPrimary
                              ? l10nOf(context).caseWsPrimaryChart
                              : l10nOf(context).caseWsSetPrimaryChart,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: Icon(
                            isPrimary
                                ? PIcons.star_rounded
                                : PIcons.star_border_rounded,
                            color: isPrimary
                                ? AppTheme.gold
                                : AppTheme.textMuted,
                            size: 20,
                          ),
                          onPressed: () {
                            if (_caseId != null && ParabolaBridge.isAvailable) {
                              final up = ParabolaBridge().updateCaseMeta(
                                caseId: _caseId!,
                                primaryChartId: cid,
                              );
                              if (up != null) setState(() => _caseData = up);
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                        ChartAvatar(
                          key: Key('case_chart_avatar_$cid'),
                          caseId: _caseId,
                          chart: ch,
                          media: _media,
                          size: 32,
                          excludeSemantics: true,
                          fallback: const SizedBox.shrink(),
                        ),
                        if (ChartPhotoRef.of(ch) != null) const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (linkedFrom != null) ...[
                          Tooltip(
                            message: l10nOf(context).chartLinkedFrom(linkedFrom),
                            child: Semantics(
                              label: l10nOf(context).chartLinkedFrom(linkedFrom),
                              excludeSemantics: true,
                              child: Container(
                                key: Key('chart_link_badge_$cid'),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Icon(PIcons.link_rounded, size: 11, color: AppTheme.primary),
                                  const SizedBox(width: 3),
                                  Text(
                                    l10nOf(context).chartLinkBadge,
                                    style: TextStyle(
                                      color: AppTheme.primary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (desig == 'client' || desig == 'self') ...[
                          Container(
                            key: Key('chart_desig_badge_$cid'),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: (desig == 'client'
                                      ? AppTheme.gold
                                      : AppTheme.success)
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              desig == 'client' ? 'CLIENT' : 'SELF',
                              style: TextStyle(
                                color: desig == 'client'
                                    ? AppTheme.gold
                                    : AppTheme.success,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            role,
                            style: TextStyle(
                              color: AppTheme.primaryText,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (isChartEncrypted) ...[
                          const SizedBox(width: 6),
                          Icon(
                            PIcons.enhanced_encryption_rounded,
                            size: 14,
                            color: AppTheme.success,
                          ),
                        ],
                        if (!hasHouses) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.warning.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              l10nOf(context).caseWsHouseless,
                              style: TextStyle(
                                color: AppTheme.warning,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                        IconButton(
                          key: Key('case_chart_print_$cid'),
                          tooltip: l10nOf(context).printAction,
                          visualDensity: AppDensity.compact,
                          icon: Icon(PIcons.print_rounded, size: 17, color: AppTheme.textMuted),
                          onPressed: () => showPrintSheet(
                              context, (l) => savedChartJob(l, ch, caseId: _caseId, media: _media)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          l10nOf(context).caseWsDateLine('$dateDisp', '$precision'),
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 12),
                        ),
                        Text(
                          l10nOf(context).caseWsTimeLine('${timeStr ?? timeType}'),
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 12),
                        ),
                        Text(
                          hasLoc
                              ? l10nOf(context).caseWsLocationLine('${locName ?? l10nOf(context).caseWsCoordinates}')
                              : l10nOf(context).caseWsLocationUnknown,
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                    if (contactInfo != null && !contactInfo.isEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceHighlight,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Icon(PIcons.contact_mail_outlined,
                                size: 14, color: AppTheme.secondary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                [
                                  if ((contactInfo.phone ?? '').isNotEmpty)
                                    contactInfo.phone!,
                                  if ((contactInfo.email ?? '').isNotEmpty)
                                    contactInfo.email!,
                                  if (contactInfo.formattedAddress.isNotEmpty)
                                    contactInfo.formattedAddress,
                                ].join(' • '),
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 11.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _chartActionButton(
                          icon: PIcons.donut_large_rounded,
                          label: l10nOf(context).caseWsActionChartWheel,
                          onPressed: () => _openTabbedCharts(ch),
                        ),
                        if (AppThemeController.instance.multiTabEnabled)
                          _chartActionButton(
                            key: Key('case_chart_browser_tab_$cid'),
                            icon: PIcons.tab_rounded,
                            label: l10nOf(context).caseWsActionInTab,
                            foregroundColor: AppTheme.primary,
                            borderColor:
                                AppTheme.primary.withValues(alpha: 0.45),
                            onPressed: () {
                              WorkspaceTabManager.instance.openTab(
                                route: '/chart_view',
                                kind: 'chart',
                                title: _displayChartTitle(ch),
                                args: _chartToViewArgs(ch),
                              );
                            },
                          ),
                        if (precision == 'year_only' || ch['month'] == null)
                          _chartActionButton(
                            key: Key('case_chart_year_ephem_$cid'),
                            icon: PIcons.calendar_month_rounded,
                            label: l10nOf(context).caseWsActionYearEphemeris,
                            foregroundColor: AppTheme.secondary,
                            borderColor:
                                AppTheme.secondary.withValues(alpha: 0.4),
                            onPressed: () => _openYearBreakdown(ch),
                          ),
                        if (precision != 'year_only' && ch['month'] != null)
                          _chartActionButton(
                            key: Key('case_chart_progressions_$cid'),
                            icon: PIcons.trending_up_rounded,
                            label: l10nOf(context).progTitle,
                            foregroundColor: AppTheme.primary,
                            borderColor: AppTheme.primary.withValues(alpha: 0.4),
                            onPressed: () => Navigator.pushNamed(context, '/progressions',
                                arguments: _chartToViewArgs(ch)),
                          ),
                        _chartActionButton(
                          icon: PIcons.timeline_rounded,
                          label: l10nOf(context).caseWsActionZr,
                          foregroundColor: AppTheme.primary,
                          borderColor: AppTheme.primary.withValues(alpha: 0.4),
                          onPressed: () {
                            final title = _displayChartTitle(ch);
                            Navigator.pushNamed(
                              context,
                              '/zr_view',
                              arguments: {
                                'jd': (ch['jdUt'] as num?)?.toDouble() ??
                                    2451545.0,
                                'lat': (ch['lat'] as num?)?.toDouble() ?? 0.0,
                                'lon': (ch['lon'] as num?)?.toDouble() ?? 0.0,
                                'isDayBirth': true,
                                'label': title,
                                'name': title,
                                'caseId': _caseId,
                                'chartId': cid,
                              },
                            );
                          },
                        ),
                        if (hasLoc)
                          _chartActionButton(
                            icon: PIcons.public_rounded,
                            label: 'ACG',
                            onPressed: () {
                              final title = _displayChartTitle(ch);
                              Navigator.pushNamed(
                                context,
                                '/acg_view',
                                arguments: {
                                  'jd': (ch['jdUt'] as num?)?.toDouble() ??
                                      2451545.0,
                                  'lat':
                                      (ch['lat'] as num?)?.toDouble() ?? 0.0,
                                  'lon':
                                      (ch['lon'] as num?)?.toDouble() ?? 0.0,
                                  'label': title,
                                  'name': title,
                                },
                              );
                            },
                          ),
                        _chartActionButton(
                          icon: PIcons.auto_awesome_rounded,
                          label: l10nOf(context).caseWsActionSky,
                          foregroundColor: AppTheme.secondary,
                          onPressed: () => _openPlanetarium(ch),
                        ),
                        _chartActionButton(
                          icon: PIcons.saved_search_rounded,
                          label: l10nOf(context).caseWsActionPatternSearch,
                          foregroundColor: AppTheme.secondary,
                          borderColor:
                              AppTheme.secondary.withValues(alpha: 0.45),
                          onPressed: () => Navigator.pushNamed(
                            context,
                            '/pattern_search',
                            arguments: {
                              'caseId': _caseId,
                              'chartId': ch['id'],
                              'caseTitle': _caseData?['title'],
                              if (ch['jdUt'] != null)
                                'jdUt': (ch['jdUt'] as num).toDouble(),
                              if (ch['siderealAyanamsa'] != null)
                                'siderealAyanamsa':
                                    (ch['siderealAyanamsa'] as num).toInt(),
                            },
                          ),
                        ),
                        _chartActionButton(
                          icon: PIcons.qr_code_2_rounded,
                          label: 'QR',
                          foregroundColor: AppTheme.primary,
                          onPressed: _caseId == null
                              ? null
                              : () => showQrShareSheet(
                                    context,
                                    caseId: _caseId,
                                    chartId: cid,
                                    fallbackTitle: label,
                                    stickerContext: {
                                      ...ch,
                                      'title': label,
                                      'hasLocation': ch['locationKnown'] ==
                                              true &&
                                          ch['lat'] != null &&
                                          ch['lon'] != null,
                                    },
                                  ),
                        ),
                        _chartActionButton(
                          key: Key('case_chart_move_$cid'),
                          icon: PIcons.drive_file_move_outlined,
                          label: l10nOf(context).caseWsActionMove,
                          foregroundColor: AppTheme.primary,
                          onPressed: () {
                            showSaveOrAttachChartSheet(
                              context,
                              chartArgs: _chartToViewArgs(ch),
                              currentCaseId: _caseId,
                              currentCaseTitle: _caseData?['title'] as String?,
                              currentChartId: cid,
                              onChanged: () {
                                if (mounted) _loadCase();
                              },
                            );
                          },
                        ),
                        if (_caseId != null)
                          _chartActionButton(
                            key: Key('case_chart_link_other_$cid'),
                            icon: PIcons.link_rounded,
                            label: l10nOf(context).chartLinkAlsoAdd,
                            foregroundColor: AppTheme.primary,
                            onPressed: () =>
                                showLinkChartToOtherCaseSheet(context, caseId: _caseId!, chart: ch),
                          ),
                        _chartActionButton(
                          key: Key('case_chart_designation_btn_$cid'),
                          icon: alertsOptIn
                              ? PIcons.notifications_active_outlined
                              : PIcons.badge_outlined,
                          label: desig == 'client'
                              ? (alertsOptIn ? l10nOf(context).caseWsClientAlertsOn : l10nOf(context).caseWsClient)
                              : (alertsOptIn
                                  ? l10nOf(context).caseWsAlertsOn
                                  : l10nOf(context).caseWsDesignationAlerts),
                          foregroundColor: desig == 'client'
                              ? AppTheme.gold
                              : AppTheme.secondary,
                          onPressed: _caseId == null
                              ? null
                              : () => _showChartDesignationAndAlertsSheet(ch),
                        ),
                        if (desig != 'event')
                          _chartActionButton(
                            key: Key('case_chart_contact_btn_$cid'),
                            icon: PIcons.contacts_outlined,
                            label: contactInfo != null && !contactInfo.isEmpty
                                ? l10nOf(context).caseWsContact
                                : l10nOf(context).caseWsAddContact,
                            onPressed: _caseId == null
                                ? null
                                : () => _showChartContactEditorDialog(ch),
                          ),
                        _chartActionButton(
                          key: Key('case_chart_security_btn_$cid'),
                          icon: isChartEncrypted
                              ? PIcons.enhanced_encryption_rounded
                              : PIcons.lock_outline_rounded,
                          label: isChartEncrypted ? l10nOf(context).caseWsLockDecrypt : l10nOf(context).caseWsEncrypt,
                          foregroundColor: isChartEncrypted
                              ? AppTheme.success
                              : AppTheme.textMuted,
                          onPressed: _caseId == null
                              ? null
                              : () => _showItemSecurityDialog(
                                    scopeKind: 'chart',
                                    caseId: homeCaseId,
                                    itemId: cid,
                                    label: label,
                                    isEncrypted: isChartEncrypted,
                                    isLocked: isChartLocked,
                                  ),
                        ),
                        if (!isChartLocked && _caseId != null)
                          Tooltip(
                            message: l10nOf(context).photoOptionsFor(label),
                            child: _chartActionButton(
                              key: Key('case_chart_photo_btn_$cid'),
                              icon: PIcons.photo_camera_outlined,
                              label: ChartPhotoRef.of(ch) == null
                                  ? l10nOf(context).photoAdd
                                  : l10nOf(context).photoChange,
                              onPressed: () async {
                                await showChartPhotoActions(context,
                                    caseId: _caseId!, chart: ch, onChanged: (up) {
                                  if (mounted) setState(() => _caseData = up);
                                });
                              },
                            ),
                          ),
                        if (!isChartLocked && _caseId != null)
                          IconButton(
                            key: Key('edit_chart_$cid'),
                            tooltip: l10nOf(context).chartEditTooltip,
                            icon: Icon(PIcons.edit_outlined,
                                color: AppTheme.secondary, size: 19),
                            onPressed: () => _editChartInCase(ch),
                          ),
                        if (linkedFrom != null)
                          IconButton(
                            key: Key('unlink_chart_$cid'),
                            tooltip: l10nOf(context).chartLinkRemove(label, linkedFrom),
                            icon: Icon(PIcons.link_off_rounded, color: AppTheme.error, size: 19),
                            onPressed: () => _unlinkChart(ch),
                          )
                        else
                        IconButton(
                          key: Key('delete_chart_$cid'),
                          tooltip: l10nOf(context).caseWsDeleteChartTooltip,
                          icon: Icon(PIcons.delete_outline_rounded,
                              color: AppTheme.error, size: 19),
                          onPressed: () => _confirmAndSoftDelete(
                            kind: 'chart',
                            itemId: cid,
                            itemLabel: label,
                            title: l10nOf(context).caseWsDeleteChartTitle(label),
                            message:
                                l10nOf(context).caseWsDeleteChartMessage,
                            performDelete: () =>
                                ParabolaBridge().deleteCaseChart(
                              caseId: _caseId!,
                              chartId: cid,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompareTab() {
    if (_charts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10nOf(context).caseWsCompareNeedsChart,
              style: TextStyle(color: AppTheme.textMuted),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _addChartToCase,
              icon: const Icon(PIcons.add_rounded, size: 18),
              label: Text(l10nOf(context).caseAddChartButton),
            ),
          ],
        ),
      );
    }

    final options = [
      ..._charts.map((c) => (c['id'] as String, c['label'] as String)),
      (_liveSkyCompareId, l10nOf(context).caseWsCurrentSkyLive),
    ];

    final chartA = _comparison?['chartA'] as Map<String, dynamic>?;
    final chartB = _comparison?['chartB'] as Map<String, dynamic>?;
    final crossAspects =
        ((_comparison?['crossAspects'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
    final bInA = ((_comparison?['bInAHouses'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final aInB = ((_comparison?['aInBHouses'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();

    List<Map<String, dynamic>> enrichPlanets(List? raw) {
      return (raw ?? const []).map((e) {
        final m = (e as Map).cast<String, dynamic>();
        final name = m['name'] as String? ?? '';
        return {...m, 'glyph': m['glyph'] ?? bodyGlyph(name)};
      }).toList();
    }

    final manifest = _compareTimeline?.manifest;
    final tlFrame = _compareTimeline?.currentFrame;
    final manifestRings = manifest?.referenceRings ?? const <TimelineReferenceRingModel>[];
    final hasLiveScrubOuter = tlFrame != null && tlFrame.planets.isNotEmpty;

    final innerPlanets = manifestRings.isNotEmpty
        ? enrichPlanets(manifestRings.first.planets)
        : enrichPlanets(chartA?['planets'] as List?);
    final innerCusps = manifestRings.isNotEmpty
        ? (manifestRings.first.hasHouses ? manifestRings.first.cusps : <double>[])
        : (chartA?['hasHouses'] == true
            ? ((chartA?['cusps'] as List?) ?? const [])
                .map((e) => (e as num).toDouble())
                .toList()
            : <double>[]);

    final ringColors = <Color>[
      AppTheme.secondary,
      AppTheme.gold,
      AppTheme.success,
    ];
    final extraRings = <ChartWheelRing>[
      for (int i = 1; i < manifestRings.length && i <= 3; i++)
        ChartWheelRing(
          label: manifestRings[i].label,
          planets: enrichPlanets(manifestRings[i].planets),
          color: ringColors[(i - 1) % ringColors.length],
        ),
    ];

    final outerPlanets = hasLiveScrubOuter
        ? enrichPlanets(tlFrame.planets)
        : enrichPlanets(chartB?['planets'] as List?);
    final useLiveScrubAspects =
        (_compareTimelineScrubbed || _compareSelectedIds.length >= 3) &&
            hasLiveScrubOuter &&
            tlFrame.crossAspects.isNotEmpty;
    final activeCrossAspects = useLiveScrubAspects
        ? tlFrame.crossAspects
        : (crossAspects.isNotEmpty
            ? crossAspects
            : (tlFrame?.crossAspects ?? const <Map<String, dynamic>>[]));

    return ListView(
      key: const Key('case_compare_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10nOf(context).caseWsMultiWheelHeading,
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _charts.map((c) {
                  final cid = c['id'] as String? ?? '';
                  final clabel = c['label'] as String? ?? 'Chart';
                  final idx = _compareSelectedIds.indexOf(cid);
                  final selected = idx >= 0;
                  return FilterChip(
                    key: Key('case_compare_chart_chip_$cid'),
                    selected: selected,
                    avatar: ChartPhotoRef.of(c) == null
                        ? null
                        : ChartAvatar(
                            caseId: _caseId,
                            chart: c,
                            media: _media,
                            size: 20,
                            excludeSemantics: true,
                            fallback: const SizedBox.shrink(),
                          ),
                    label: Text(
                      selected ? '${idx + 1}. $clabel' : clabel,
                      style: TextStyle(
                        color: selected ? AppTheme.primaryText : AppTheme.text,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selectedColor: AppTheme.primary.withValues(alpha: 0.16),
                    checkmarkColor: AppTheme.primary,
                    onSelected: (on) {
                      setState(() {
                        if (on) {
                          if (!_compareSelectedIds.contains(cid) &&
                              _compareSelectedIds.length < 4) {
                            _compareSelectedIds.add(cid);
                          }
                        } else if (_compareSelectedIds.length > 1) {
                          _compareSelectedIds.remove(cid);
                        }
                        if (_compareSelectedIds.isNotEmpty) {
                          _compareIdA = _compareSelectedIds.first;
                        }
                        if (_compareSelectedIds.length >= 2) {
                          _compareIdB = _compareSelectedIds[1];
                        }
                        if (_compareSelectedIds.length >= 3) {
                          _compareTimelineScrubbed = true;
                        }
                      });
                      _syncCompareTimeline(forceImmediate: true);
                      _runComparison();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      initialValue: options.any((o) => o.$1 == _compareIdA)
                          ? _compareIdA
                          : options.first.$1,
                      isExpanded: true,
                      dropdownColor: AppTheme.surfaceHighlight,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: InputDecoration(labelText: l10nOf(context).caseWsInnerWheel),
                      items: options
                          .map((o) => DropdownMenuItem(
                                value: o.$1,
                                child: Text(o.$2, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        setState(() => _compareIdA = v);
                        _runComparison();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      initialValue: options.any((o) => o.$1 == _compareIdB)
                          ? _compareIdB
                          : options.last.$1,
                      isExpanded: true,
                      dropdownColor: AppTheme.surfaceHighlight,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: InputDecoration(labelText: l10nOf(context).caseWsOuterWheel),
                      items: options
                          .map((o) => DropdownMenuItem(
                                value: o.$1,
                                child: Text(o.$2, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        setState(() => _compareIdB = v);
                        _runComparison();
                      },
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _comparing ? null : _runComparison,
                    icon: const Icon(PIcons.compare_arrows_rounded, size: 17),
                    label: Text(_comparing ? l10nOf(context).caseWsComparing : l10nOf(context).caseWsTabCompare),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_compareTimeline != null || _comparison != null) ...[
          if (manifestRings.isNotEmpty || extraRings.isNotEmpty || hasLiveScrubOuter)
            Padding(
              key: const Key('case_compare_ring_legend'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _ringLegendPill(
                    manifestRings.isNotEmpty
                        ? l10nOf(context).caseWsInnerLegend(manifestRings.first.label)
                        : l10nOf(context).caseWsInnerWheel,
                    AppTheme.primary,
                  ),
                  for (final r in extraRings)
                    _ringLegendPill(l10nOf(context).caseWsRingLegend(r.label), r.color),
                  _ringLegendPill(
                    hasLiveScrubOuter
                        ? l10nOf(context).caseWsOuterTransitLegend(formatChartMoment(tlFrame.jdUt,
                            lat: tlFrame.lat, lon: tlFrame.lon, hasLocation: tlFrame.hasLocation))
                        : l10nOf(context).caseWsOuterWheel,
                    AppTheme.secondary,
                  ),
                ],
              ),
            ),
          if (innerPlanets.isNotEmpty || outerPlanets.isNotEmpty)
            ListenableBuilder(
              listenable: AppThemeController.instance,
              builder: (context, _) {
                final chartGlass = AppThemeController.instance.chartAppearance;
                return ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: ChartWallpaperBackdrop(
                    appearance: chartGlass,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final wheelSize =
                              math.min(constraints.maxWidth, 380.0);
                          return Center(
                            child: FrostedWheelFrame(
                              enabled: chartGlass.wheelFrostedGlass ||
                                  AppTheme.isGlassTheme,
                              blurSigma: chartGlass.wheelBlurSigma,
                              wheelSize: wheelSize,
                              borderColor: AppTheme.border,
                              child: SizedBox(
                                width: wheelSize,
                                height: wheelSize,
                                child: CustomPaint(
                                  painter: ChartWheelPainter(
                                    innerPlanets,
                                    innerCusps,
                                    extraRings: extraRings,
                                    outerPlanets: outerPlanets,
                                    crossAspects: activeCrossAspects,
                                    showLots: false,
                                    drawInnerPlanetGlyphs: true,
                                    backgroundOpacity:
                                        chartGlass.wheelFrostedGlass ||
                                                AppTheme.isGlassTheme
                                            ? chartGlass.wheelGlassOpacity
                                            : 1.0,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          if (_compareTimeline != null) ...[
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _compareTimeline!,
              builder: (context, _) {
                final tl = _compareTimeline!;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final item in [
                            ('10Y', l10nOf(context).caseWsSpanHorizon, 'case_compare_span_10y'),
                            ('1Y', '±6M', 'case_compare_span_1y'),
                            ('30Y', '±15Y', 'case_compare_span_30y'),
                            ('LIFE', l10nOf(context).caseWsSpanCycleMap, 'case_compare_span_life'),
                            ('FULL', l10nOf(context).caseWsSpanFull, 'case_compare_span_full'),
                          ])
                            ChoiceChip(
                              key: Key(item.$3),
                              label: Text(
                                item.$1 == 'LIFE'
                                    ? l10nOf(context).caseWsSpanCycleMapYears(_compareLifeYears.round())
                                    : item.$2,
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: _compareSpanCode == item.$1,
                              onSelected: (_) {
                                if (item.$1 == 'LIFE' &&
                                    !AppThemeController
                                        .instance.cycleMapConfirmed) {
                                  _showCompareCycleMapConfirmDialog();
                                  return;
                                }
                                setState(() {
                                  _compareSpanCode = item.$1;
                                  _compareTimelineScrubbed = true;
                                });
                                _syncCompareTimeline(forceImmediate: true);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ChartTimelineScrubberBar(
                        key: const Key('case_compare_timeline_scrubber'),
                        controller: tl,
                        compact: true,
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 16),
          _buildCompareSectionCard(
            l10nOf(context).caseWsCrossAspects(activeCrossAspects.length),
            activeCrossAspects.isEmpty
                ? Text(l10nOf(context).caseWsNoCrossAspects,
                    style: TextStyle(color: AppTheme.textMuted))
                : Column(
                    children: List<Widget>.generate(
                      activeCrossAspects.take(24).length,
                      (idx) {
                        final asp = activeCrossAspects[idx];
                        final name = asp['aspectName'] as String? ?? '';
                        final bodyA = asp['bodyA'] as String? ?? '';
                        final bodyB = asp['bodyB'] as String? ?? '';
                        final col = kAspectColors[name] ?? AppTheme.textMuted;
                        final orb = (asp['orbDeg'] as num?)?.toDouble() ?? 0.0;
                        final applying = asp['isApplying'] as bool?;
                        final certain = asp['certain'] != false;
                        final ringTag =
                            (asp['chartLabel'] as String?)?.isNotEmpty == true
                                ? ' [${asp['chartLabel']}]'
                                : '';
                        final links = resolveTransitKnowledgeLinks(
                          bodyA: bodyA,
                          bodyB: bodyB,
                          aspectName: name,
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: InkWell(
                            key: Key('case_compare_aspect_$idx'),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => showTransitTooltipDialog(
                              context,
                              title:
                                  '${bodyGlyph(bodyA)} ${localizeAstroName(l10nOf(context), bodyA)} ${kAspectGlyphs[name] ?? name} ${bodyGlyph(bodyB)} ${localizeAstroName(l10nOf(context), bodyB)}$ringTag',
                              subtitle:
                                  '${localizeAstroName(l10nOf(context), bodyA)} ${localizeAstroName(l10nOf(context), name).toLowerCase()} ${localizeAstroName(l10nOf(context), bodyB)}$ringTag',
                              bodyA: bodyA,
                              bodyB: bodyB,
                              aspectName: name,
                              orbDeg: orb,
                              isApplying: applying,
                              chartLabel: asp['chartLabel'] as String?,
                              dateDisplay: tlFrame == null
                                  ? null
                                  : formatChartMoment(tlFrame.jdUt,
                                      lat: tlFrame.lat,
                                      lon: tlFrame.lon,
                                      hasLocation: tlFrame.hasLocation),
                              accentColor: col,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 9),
                              decoration: BoxDecoration(
                                color: AppTheme.background.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${bodyGlyph(bodyA)} ${localizeAstroName(l10nOf(context), bodyA)} ${kAspectGlyphs[name] ?? name} ${bodyGlyph(bodyB)} ${localizeAstroName(l10nOf(context), bodyB)}$ringTag',
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontSize: 13.5,
                                      fontFamily: 'AstroSymbols',
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '${localizeAstroName(l10nOf(context), name)} (${formatDecimal(orb, 2)}°)',
                                        style: TextStyle(
                                          color: col,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: (certain
                                                  ? AppTheme.success
                                                  : AppTheme.warning)
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          certain ? l10nOf(context).caseWsCertain : l10nOf(context).caseWsTimeDependent,
                                          style: TextStyle(
                                            color: certain
                                                ? AppTheme.success
                                                : AppTheme.warning,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (final link in links.take(3))
                                        InkWell(
                                          onTap: () =>
                                              showKnowledgebaseArticleSheet(
                                            context,
                                            slug: link.slug,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppTheme.secondary
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                  color: AppTheme.secondary
                                                      .withValues(alpha: 0.4)),
                                            ),
                                            child: Text(
                                              '${link.label} →',
                                              style: TextStyle(
                                                color: AppTheme.secondary,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                decoration:
                                                    TextDecoration.underline,
                                                decorationColor:
                                                    AppTheme.secondary
                                                        .withValues(alpha: 0.6),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          if (bInA.isNotEmpty)
            _buildCompareSectionCard(
              l10nOf(context).caseWsOuterInInner,
              _buildOverlayList(bInA),
            ),
          if (aInB.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildCompareSectionCard(
              l10nOf(context).caseWsInnerInOuter,
              _buildOverlayList(aInB),
            ),
          ],
        ],
      ],
    );
  }

  Widget _ringLegendPill(String text, Color color) =>
      AstroStatusPill(label: text, color: color);

  Future<void> _showCompareCycleMapConfirmDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        key: const Key('cycle_map_framing_dialog'),
        title: Text(l10nOf(context).caseWsCycleMapTitle),
        content: Text(
          l10nOf(context).caseWsCycleMapBody,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12, height: 1.4),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10nOf(context).actionCancel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            key: const Key('cycle_map_confirm_btn'),
            onPressed: () {
              AppThemeController.instance.markCycleMapConfirmed();
              Navigator.pop(ctx);
              setState(() {
                _compareSpanCode = 'LIFE';
                _compareTimelineScrubbed = true;
              });
              _syncCompareTimeline(forceImmediate: true);
            },
            child: Text(l10nOf(context).caseWsOpenCycleMap),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareSectionCard(String title, Widget child) =>
      AstroSectionCard(title: title, child: child);

  Widget _buildOverlayList(List<Map<String, dynamic>> overlays) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: overlays
          .map(
            (o) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHighlight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                '${o['bodyName']} → House ${o['house']} (${o['signName']})',
                style: TextStyle(color: AppTheme.text, fontSize: 12),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildNotesTab() {
    if (_caseData?['isLocked'] == true) {
      return _buildLockedPlaceholderCard(
        scopeKind: 'case',
        caseId: _caseId ?? '',
        title: l10nOf(context).caseWsNotesLockedTitle,
        subtitle: l10nOf(context).caseWsNotesLockedSubtitle,
      );
    }
    final sorted = List<Map<String, dynamic>>.from(_notes)
      ..sort((a, b) {
        final pa = a['pinned'] == true ? 0 : 1;
        final pb = b['pinned'] == true ? 0 : 1;
        if (pa != pb) return pa.compareTo(pb);
        return ((b['updatedUtc'] as String?) ?? '')
            .compareTo((a['updatedUtc'] as String?) ?? '');
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10nOf(context).caseWsNotesHeading,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _openNoteDialog(),
                icon: const Icon(PIcons.note_add_rounded, size: 16),
                label: Text(l10nOf(context).caseWsNewDocument),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const Key('case_journal_entry'),
                onPressed: _openJournalEntry,
                icon: const Icon(Icons.auto_stories_outlined, size: 16),
                label: Text(l10nOf(context).caseWsJournalEntry),
              ),
            ],
          ),
        ),
        Expanded(
          child: sorted.isEmpty
              ? Center(
                  child: Text(
                    l10nOf(context).caseWsNoNotes,
                    style: TextStyle(color: AppTheme.textMuted),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: sorted.length,
                  itemBuilder: (context, idx) {
                    final n = sorted[idx];
                    final pinned = n['pinned'] == true;
                    final noteId = n['id'] as String? ?? '';
                    final noteTitle = (n['title'] as String?) ?? 'Note';
                    final noteEncrypted = n['isEncrypted'] == true;
                    final noteLocked = n['isLocked'] == true;
                    if (noteLocked) {
                      return _buildLockedItemCard(
                        cardKey: Key('locked_note_card_$noteId'),
                        scopeKind: 'note',
                        itemId: noteId,
                        label: noteTitle,
                        title: l10nOf(context).caseWsEncryptedNote('$noteTitle'),
                      );
                    }
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: pinned
                              ? AppTheme.secondary.withValues(alpha: 0.55)
                              : AppTheme.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (pinned)
                                Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(PIcons.push_pin_rounded,
                                      size: 16, color: AppTheme.secondary),
                                ),
                              Expanded(
                                child: Text(
                                  n['title'] as String? ?? 'Note',
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              _itemSecurityIconButton(
                                scopeKind: 'note',
                                itemId: noteId,
                                label: noteTitle,
                                isEncrypted: noteEncrypted,
                                isLocked: noteLocked,
                                encryptTooltip: l10nOf(context).caseWsEncryptNote,
                                manageTooltip: l10nOf(context).caseWsManageNoteEncryption,
                                size: 18,
                                compact: false,
                              ),
                              IconButton(
                                tooltip: l10nOf(context).caseWsEditNote,
                                icon: Icon(PIcons.edit_outlined,
                                    size: 18, color: AppTheme.textMuted),
                                onPressed: () => _openNoteDialog(n),
                              ),
                              IconButton(
                                tooltip: l10nOf(context).caseWsDeleteNote,
                                icon: Icon(PIcons.delete_outline_rounded,
                                    size: 18, color: AppTheme.error),
                                onPressed: () {
                                  final noteId = n['id'] as String;
                                  final noteTitle =
                                      (n['title'] as String?) ?? 'Note';
                                  _confirmAndSoftDelete(
                                    kind: 'note',
                                    itemId: noteId,
                                    itemLabel: noteTitle,
                                    title:
                                        l10nOf(context).caseWsDeleteNoteTitle('$noteTitle'),
                                    message:
                                        l10nOf(context).caseWsDeleteNoteMessage,
                                    performDelete: () =>
                                        ParabolaBridge().deleteCaseNote(
                                      caseId: _caseId!,
                                      noteId: noteId,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            n['content'] as String? ?? '',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildZrPagesTab() {
    if (_caseData?['isLocked'] == true) {
      return _buildLockedPlaceholderCard(
        scopeKind: 'case',
        caseId: _caseId ?? '',
        title: l10nOf(context).caseWsZrLockedTitle,
        subtitle: l10nOf(context).caseWsZrLockedSubtitle,
      );
    }
    if (_zrPages.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            l10nOf(context).caseWsNoZr,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    return ListView.builder(
      key: const Key('case_zr_list'),
      padding: const EdgeInsets.all(16),
      itemCount: _zrPages.length,
      itemBuilder: (context, idx) {
        final zp = _zrPages[idx];
        final zrId = (zp['id'] as String?) ?? '';
        final zrTitle = (zp['title'] as String?) ?? 'Saved ZR Page';
        final zrEncrypted = zp['isEncrypted'] == true;
        final zrLocked = zp['isLocked'] == true;
        if (zrLocked) {
          return _buildLockedItemCard(
            cardKey: Key('locked_zr_card_$zrId'),
            scopeKind: 'zr_page',
            itemId: zrId,
            label: zrTitle,
            title: l10nOf(context).caseWsEncryptedZr('$zrTitle'),
          );
        }
        final chartId = zp['chartId'] as String?;
        final chart = _charts.cast<Map<String, dynamic>?>().firstWhere(
              (c) => c?['id'] == chartId,
              orElse: () => _primaryChart,
            );
        final expanded = ((zp['expandedKeys'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppTheme.border),
              ),
              leading: Icon(PIcons.timeline_rounded,
                  color: AppTheme.secondary),
              title: Text(
                zp['title'] as String? ?? 'Saved ZR Page',
                style: TextStyle(
                    color: AppTheme.text, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Lot of ${zp['lotName']} • ${((zp['spanYears'] as num?) ?? 100).round()}y • ${expanded.length} expanded branch(es)',
                style:
                    TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              onTap: chart == null
                  ? null
                  : () {
                      Navigator.pushNamed(
                        context,
                        '/zr_view',
                        arguments: {
                          'jd': (chart['jdUt'] as num?)?.toDouble() ??
                              2451545.0,
                          'lat': (chart['lat'] as num?)?.toDouble() ?? 0.0,
                          'lon': (chart['lon'] as num?)?.toDouble() ?? 0.0,
                          'isDayBirth': true,
                          'name': '${_caseData?['title']} — ${zp['title']}',
                          'caseId': _caseId,
                          'chartId': chart['id'],
                          'initialLotIndex':
                              (zp['lotIndex'] as num?)?.toInt() ?? 0,
                          'initialExpandedKeys': expanded,
                          'spanYears':
                              (zp['spanYears'] as num?)?.toDouble() ?? 100.0,
                          'savedTitle': zp['title'],
                        },
                      );
                    },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _itemSecurityIconButton(
                    scopeKind: 'zr_page',
                    itemId: zrId,
                    label: zrTitle,
                    isEncrypted: zrEncrypted,
                    isLocked: zrLocked,
                    encryptTooltip: l10nOf(context).caseWsEncryptZr,
                    manageTooltip: l10nOf(context).caseWsManageZrEncryption,
                  ),
                  IconButton(
                    tooltip: l10nOf(context).caseWsDeleteZr,
                    icon: Icon(PIcons.delete_outline_rounded,
                        color: AppTheme.error),
                    onPressed: () {
                      final zrId = zp['id'] as String;
                      final zrTitle =
                          (zp['title'] as String?) ?? 'Saved ZR Page';
                      _confirmAndSoftDelete(
                        kind: 'zr_page',
                        itemId: zrId,
                        itemLabel: zrTitle,
                        title: l10nOf(context).caseWsDeleteZrTitle('$zrTitle'),
                        message:
                            l10nOf(context).caseWsDeleteZrMessage,
                        performDelete: () => ParabolaBridge().deleteCaseZrPage(
                          caseId: _caseId!,
                          zrId: zrId,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openMediaExternal(String absPath, String filename) async {
    if (absPath.isEmpty) return;
    final ok = await ParabolaPlatformService.instance.openFile(absPath);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                l10nOf(context).caseWsNoViewer(filename))),
      );
    }
  }

  Future<void> _shareMediaFile(
      String absPath, String filename, String? caption) async {
    if (absPath.isEmpty) return;
    await ParabolaPlatformService.instance.shareFile(
      absPath,
      title: filename,
      text: (caption != null && caption.isNotEmpty) ? caption : filename,
    );
  }

  Widget _buildMediaTab() {
    if (_caseData?['isLocked'] == true) {
      return _buildLockedPlaceholderCard(
        scopeKind: 'case',
        caseId: _caseId ?? '',
        title: l10nOf(context).caseWsMediaLockedTitle,
        subtitle: l10nOf(context).caseWsMediaLockedSubtitle,
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Text(
                  l10nOf(context).caseWsMediaHeading,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _attachMediaDialog,
                  icon: const Icon(PIcons.attach_file_rounded, size: 16),
                  label: Text(l10nOf(context).caseWsAttachFile),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _media.isEmpty
              ? Center(
                  child: Text(
                    l10nOf(context).caseWsNoMedia,
                    style: TextStyle(color: AppTheme.textMuted),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _media.length,
                  itemBuilder: (context, idx) {
                    final m = _media[idx];
                    final mediaId = (m['id'] as String?) ?? '';
                    final kind = (m['mediaKind'] as String?) ?? 'other';
                    final absPath = (m['absPath'] as String?) ?? '';
                    final filename = (m['filename'] as String?) ?? 'Media Item';
                    final caption = m['caption'] as String?;
                    final isMediaEncrypted = m['isEncrypted'] == true;
                    final isMediaLocked = m['isLocked'] == true;

                    if (isMediaLocked) {
                      return _buildLockedItemCard(
                        cardKey: Key('locked_media_card_$mediaId'),
                        scopeKind: 'media',
                        itemId: mediaId,
                        label: filename,
                        title: l10nOf(context).caseWsEncryptedMedia('$filename'),
                      );
                    }

                    final memoryBytes = isMediaEncrypted && _caseId != null
                        ? _getOrLoadMediaBytes(mediaId)
                        : null;
                    final hasFileImage = !isMediaEncrypted &&
                        kind == 'image' &&
                        absPath.isNotEmpty &&
                        File(absPath).existsSync();
                    final hasMemoryImage =
                        isMediaEncrypted && kind == 'image' && memoryBytes != null && memoryBytes.isNotEmpty;
                    final hasImage = hasFileImage || hasMemoryImage;
                    final kb = (((m['sizeBytes'] as num?) ?? 0) / 1024.0)
                        .toStringAsFixed(1);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: AppTheme.border),
                          ),
                          leading: hasImage
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: hasMemoryImage
                                      ? Image.memory(
                                          memoryBytes,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Icon(
                                            PIcons.broken_image_outlined,
                                            color: AppTheme.textMuted,
                                          ),
                                        )
                                      : Image.file(
                                          File(absPath),
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Icon(
                                            PIcons.broken_image_outlined,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                )
                              : Icon(
                                  isMediaEncrypted
                                      ? PIcons.enhanced_encryption_rounded
                                      : kind == 'document'
                                          ? PIcons.description_outlined
                                          : PIcons.insert_drive_file_outlined,
                                  color: isMediaEncrypted
                                      ? AppTheme.success
                                      : AppTheme.primary,
                                  size: 30,
                                ),
                          title: Text(
                            filename,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppTheme.text,
                                fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${caption?.isNotEmpty == true ? '$caption • ' : ''}$kb KB${isMediaEncrypted ? l10nOf(context).caseWsEncryptedSuffix : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 12),
                          ),
                          onTap: hasImage
                              ? () {
                                  showDialog<void>(
                                    context: context,
                                    builder: (ctx) => Dialog(
                                      backgroundColor: AppTheme.surface,
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxHeight: 460,
                                                maxWidth: 700,
                                              ),
                                              child: InteractiveViewer(
                                                minScale: 0.8,
                                                maxScale: 5.0,
                                                child: hasMemoryImage
                                                    ? Image.memory(memoryBytes)
                                                    : Image.file(File(absPath)),
                                              ),
                                            ),
                                            if (caption?.isNotEmpty == true) ...[
                                              const SizedBox(height: 8),
                                              Text(
                                                caption!,
                                                style: TextStyle(
                                                    color: AppTheme.text),
                                              ),
                                            ],
                                            const SizedBox(height: 10),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 6,
                                              alignment: WrapAlignment.end,
                                              children: [
                                                OutlinedButton.icon(
                                                  onPressed: () =>
                                                      _shareMediaItem(
                                                          m, absPath, filename, caption),
                                                  icon: const Icon(
                                                      PIcons.share_rounded,
                                                      size: 16),
                                                  label: Text(l10nOf(context).caseWsShare),
                                                ),
                                                OutlinedButton.icon(
                                                  onPressed: () =>
                                                      _openMediaItemExternal(
                                                          m, absPath, filename),
                                                  icon: const Icon(
                                                      PIcons.open_in_new_rounded,
                                                      size: 16),
                                                  label: Text(l10nOf(context).actionOpen),
                                                ),
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(ctx),
                                                  child: Text(l10nOf(context).actionClose),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              : (absPath.isNotEmpty || isMediaEncrypted
                                  ? () => _openMediaItemExternal(
                                      m, absPath, filename)
                                  : null),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _itemSecurityIconButton(
                                scopeKind: 'media',
                                itemId: mediaId,
                                label: filename,
                                isEncrypted: isMediaEncrypted,
                                isLocked: isMediaLocked,
                                encryptTooltip: l10nOf(context).caseWsEncryptMedia,
                                manageTooltip: l10nOf(context).caseWsManageMediaEncryption,
                              ),
                              if (absPath.isNotEmpty || isMediaEncrypted)
                                IconButton(
                                  visualDensity: AppDensity.compact,
                                  tooltip: l10nOf(context).caseWsShareFile,
                                  icon: Icon(PIcons.share_rounded,
                                      color: AppTheme.secondary, size: 19),
                                  onPressed: () => _shareMediaItem(
                                      m, absPath, filename, caption),
                                ),
                              IconButton(
                                visualDensity: AppDensity.compact,
                                tooltip: l10nOf(context).caseWsRemoveMedia,
                                icon: Icon(PIcons.delete_outline_rounded,
                                    color: AppTheme.error, size: 20),
                                onPressed: () {
                                  final mediaId = m['id'] as String;
                                  _confirmAndSoftDelete(
                                    kind: 'media',
                                    itemId: mediaId,
                                    itemLabel: filename,
                                    title:
                                        l10nOf(context).caseWsDeleteMediaTitle(filename),
                                    message:
                                        l10nOf(context).caseWsDeleteMediaMessage,
                                    performDelete: () =>
                                        ParabolaBridge().deleteCaseMedia(
                                      caseId: _caseId!,
                                      mediaId: mediaId,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Uint8List? _getOrLoadMediaBytes(String mediaId) {
    if (_decryptedMediaBytes.containsKey(mediaId)) {
      return _decryptedMediaBytes[mediaId];
    }
    if (_caseId == null || !ParabolaBridge.isAvailable) return null;
    try {
      final res = ParabolaBridge().readCaseMediaBytes(
        caseId: _caseId!,
        mediaId: mediaId,
      );
      if (res.bytes.isNotEmpty) {
        _decryptedMediaBytes[mediaId] = res.bytes;
        return res.bytes;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _resolveReadableMediaPath(
    Map<String, dynamic> m,
    String absPath,
    String filename,
  ) async {
    if (m['isEncrypted'] != true) {
      return absPath.isEmpty ? null : absPath;
    }
    final mediaId = (m['id'] as String?) ?? '';
    final bytes = _getOrLoadMediaBytes(mediaId);
    if (bytes == null || bytes.isEmpty) return null;
    final tmp = Directory.systemTemp.createTempSync('parabola_media_view_');
    _tempWorkDirs.add(tmp);
    final rawLeaf = filename.split(RegExp(r'[/\\]')).last.trim();
    final safeLeaf = rawLeaf.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final cleanName =
        (safeLeaf.isEmpty || safeLeaf == '.' || safeLeaf == '..')
            ? 'media.bin'
            : safeLeaf;
    final outFile = File('${tmp.path}${Platform.pathSeparator}$cleanName');
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile.path;
  }

  Future<void> _openMediaItemExternal(
    Map<String, dynamic> m,
    String absPath,
    String filename,
  ) async {
    final resolved = await _resolveReadableMediaPath(m, absPath, filename);
    if (resolved != null) {
      await _openMediaExternal(resolved, filename);
    }
  }

  Future<void> _shareMediaItem(
    Map<String, dynamic> m,
    String absPath,
    String filename,
    String? caption,
  ) async {
    final resolved = await _resolveReadableMediaPath(m, absPath, filename);
    if (resolved != null) {
      await _shareMediaFile(resolved, filename, caption);
    }
  }

  Widget _buildLockedItemCard({
    required Key cardKey,
    Key? buttonKey,
    required String scopeKind,
    required String itemId,
    required String label,
    required String title,
    String? subtitle,
    IconData? buttonIcon,
    EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 10),
    String? caseId,
  }) {
    final onUnlock = _caseId == null
        ? null
        : () => _showItemSecurityDialog(
              scopeKind: scopeKind,
              caseId: caseId ?? _caseId!,
              itemId: itemId,
              label: label,
              isEncrypted: true,
              isLocked: true,
            );
    return Container(
      key: cardKey,
      margin: margin,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          Icon(PIcons.lock_rounded, color: AppTheme.warning),
          SizedBox(width: subtitle != null ? 12 : 10),
          Expanded(
            child: subtitle == null
                ? Text(
                    title,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
          ),
          if (buttonIcon != null)
            ElevatedButton.icon(
              key: buttonKey,
              onPressed: onUnlock,
              icon: Icon(buttonIcon, size: 16),
              label: Text(l10nOf(context).caseWsUnlock),
            )
          else
            ElevatedButton(
              key: buttonKey,
              onPressed: onUnlock,
              child: Text(l10nOf(context).caseWsUnlock),
            ),
        ],
      ),
    );
  }

  Widget _buildLockedPlaceholderCard({
    Key? key,
    required String scopeKind,
    required String caseId,
    String? itemId,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          key: key,
          margin: const EdgeInsets.all(20),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PIcons.lock_outline_rounded,
                    size: 42, color: AppTheme.warning),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  key: const Key('workspace_unlock_case_btn'),
                  onPressed: () => _showItemSecurityDialog(
                    scopeKind: scopeKind,
                    caseId: caseId,
                    itemId: itemId,
                    label: title,
                    isEncrypted: true,
                    isLocked: true,
                  ),
                  icon: const Icon(PIcons.lock_open_rounded),
                  label: Text(l10nOf(context).caseWsUnlockItem),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showItemSecurityDialog({
    required String scopeKind,
    required String caseId,
    String? itemId,
    required String label,
    required bool isEncrypted,
    required bool isLocked,
  }) async {
    if (!ParabolaBridge.isAvailable) return;
    final vaultSt = VaultSecurityController.instance.refreshStatus();
    final selectiveEntry = vaultSt.findProtectedItem(scopeKind, caseId, itemId);

    if (isLocked) {
      final showPlatformBtn = _platSecCaps.supported &&
          (selectiveEntry == null || selectiveEntry.supportsPlatformAuth);
      final supportsPassphrase = selectiveEntry == null ||
          selectiveEntry.supportsPassphraseAuth ||
          !showPlatformBtn;

      if (selectiveEntry != null &&
          selectiveEntry.supportsPlatformAuth &&
          !selectiveEntry.supportsPassphraseAuth &&
          !_platSecCaps.supported &&
          Platform.isLinux) {
        final alias = selectiveEntry.platformKeyAlias ??
            'parabola_item_${caseId}_${itemId ?? scopeKind}';
        final platKey = await ParabolaPlatformService.instance
            .tryLegacyLinuxSecretLookup(keyId: alias);
        if (!mounted) return;
        if (platKey == null || platKey.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10nOf(context).caseWsNoKeyringKey,
              ),
            ),
          );
          return;
        }
        try {
          final st = await ParabolaBridge().unlockVaultItemAsync(
            scopeKind: scopeKind,
            caseId: caseId,
            itemId: itemId,
            platformKeyB64: platKey,
          );
          if (!mounted) return;
          VaultSecurityController.instance.setStatus(st);
          _decryptedMediaBytes.clear();
          await _loadCase();
          NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10nOf(context).caseWsUnlockFailed('$e'))),
            );
          }
        }
        return;
      }

      if (!supportsPassphrase && !showPlatformBtn) return;

      final res = await showPassphrasePromptDialog(
        context,
        dialogKey: const Key('unlock_item_dialog'),
        title: l10nOf(context).caseWsUnlockTitle(label),
        fieldLabel: l10nOf(context).caseWsItemPassphrase,
        submitLabel: l10nOf(context).caseWsUnlock,
        fieldKey: const Key('unlock_item_passphrase_field'),
        submitKey: const Key('unlock_item_passphrase_btn'),
        platformBtnKey: const Key('unlock_item_platform_btn'),
        showPlatformOption: showPlatformBtn,
        platformLabel: _platSecCaps.label,
      );
      if (res == null || !mounted) return;

      String? platKey;
      if (res.usePlatform) {
        final keyId = selectiveEntry?.platformKeyAlias ??
            'parabola_item_${caseId}_${itemId ?? scopeKind}';
        platKey = await ParabolaPlatformService.instance
            .authenticateAndGetPlatformKey(
          keyId: keyId,
          reason: l10nOf(context).caseWsUnlockReason(label),
        );
        if (!mounted || platKey == null || platKey.isEmpty) return;
      }
      try {
        final st = await ParabolaBridge().unlockVaultItemAsync(
          scopeKind: scopeKind,
          caseId: caseId,
          itemId: itemId,
          passphrase: res.usePlatform ? null : res.passphrase,
          platformKeyB64: platKey,
        );
        if (!mounted) return;
        VaultSecurityController.instance.setStatus(st);
        _decryptedMediaBytes.clear();
        await _loadCase();
        NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10nOf(context).caseWsUnlockFailed('$e'))),
          );
        }
      }
      return;
    }

    if (!isEncrypted || selectiveEntry == null) {
      final dlgRes = await showEncryptItemDialog(
        context,
        scopeKind: scopeKind,
        label: label,
        vaultStatus: vaultSt,
        platSecCaps: _platSecCaps,
      );
      if (dlgRes == null || !mounted) return;

      String? platKey;
      String? alias;
      if (dlgRes.mode == 'platform') {
        alias = 'parabola_item_${caseId}_${itemId ?? scopeKind}';
        platKey = await ParabolaPlatformService.instance
            .authenticateAndGetPlatformKey(
          keyId: alias,
          reason: l10nOf(context).caseWsProtectReason(label),
        );
        if (!mounted || platKey == null || platKey.isEmpty) return;
      }
      try {
        final updatedSt = await ParabolaBridge().encryptVaultItemAsync(
          scopeKind: scopeKind,
          caseId: caseId,
          itemId: itemId,
          useVaultKey: dlgRes.mode == 'vault_key',
          passphrase: dlgRes.mode == 'passphrase' ? dlgRes.passphrase : null,
          platformKeyB64: platKey,
          platformKeyAlias: alias,
          labelHint: label,
        );
        if (!mounted) return;
        VaultSecurityController.instance.setStatus(updatedSt);
        _decryptedMediaBytes.clear();
        await _loadCase();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10nOf(context).caseWsEncryptionFailed('$e'))),
          );
        }
      }
      return;
    }

    // Explicitly protected selective item currently unlocked -> Lock or Remove encryption
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(l10nOf(context).caseWsSecurityTitle(label),
            style: TextStyle(color: AppTheme.text, fontSize: 16)),
        content: Text(
          l10nOf(context).caseWsSecurityBody(scopeKind),
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            key: const Key('item_lock_now_btn'),
            onPressed: () => Navigator.pop(ctx, 'lock'),
            child: Text(l10nOf(context).caseWsLockNow),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            key: const Key('item_decrypt_perm_btn'),
            onPressed: () => Navigator.pop(ctx, 'decrypt'),
            child: Text(l10nOf(context).caseWsRemoveEncryption),
          ),
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10nOf(context).actionCancel)),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'lock') {
      final st = ParabolaBridge().lockVaultItem(
        scopeKind: scopeKind,
        caseId: caseId,
        itemId: itemId,
      );
      VaultSecurityController.instance.setStatus(st);
      _decryptedMediaBytes.clear();
      await _loadCase();
    } else if (choice == 'decrypt') {
      try {
        final st = await ParabolaBridge().decryptVaultItemAsync(
          scopeKind: scopeKind,
          caseId: caseId,
          itemId: itemId,
        );
        final oldAlias = selectiveEntry.platformKeyAlias?.trim();
        if (oldAlias != null && oldAlias.isNotEmpty) {
          await ParabolaPlatformService.instance
              .deletePlatformKey(keyId: oldAlias);
        }
        if (!mounted) return;
        VaultSecurityController.instance.setStatus(st);
        _decryptedMediaBytes.clear();
        await _loadCase();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10nOf(context).caseWsRemoveEncryptionFailed('$e'))),
          );
        }
      }
    }
  }

  Future<void> _showChartDesignationAndAlertsSheet(
      Map<String, dynamic> ch) async {
    if (_caseId == null || !ParabolaBridge.isAvailable) return;
    final cid = (ch['id'] as String?) ?? '';
    var desig =
        ((ch['subjectDesignation'] as String?) ?? 'personal').toLowerCase();
    var alertsOptIn = ch['alertsOptIn'] == true || desig == 'self';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          key: const Key('chart_designation_dialog'),
          backgroundColor: AppTheme.surface,
          title: Text('Designation & Alerts: ${ch['label'] ?? 'Chart'}',
              style: TextStyle(color: AppTheme.text, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SubjectDesignationPicker(
                selectedDesignation: desig,
                onSelected: (next) => setDlg(() {
                  desig = next;
                  alertsOptIn = next == 'self';
                }),
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                key: const Key('chart_designation_alerts_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  desig == 'client'
                      ? l10nOf(context).caseWsClientAlertsOptIn
                      : l10nOf(context).caseWsChartAlertsOptIn,
                  style: TextStyle(color: AppTheme.text, fontSize: 13),
                ),
                subtitle: Text(
                  desig == 'client'
                      ? 'Prompts e.g. "${ch['label']}\'s Saturn Return is coming up; check in?"'
                      : l10nOf(context).caseWsAlertsDescription,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                value: alertsOptIn,
                onChanged: (v) => setDlg(() => alertsOptIn = v),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10nOf(context).actionCancel)),
            ElevatedButton(
              key: const Key('chart_designation_save_btn'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10nOf(context).actionSave),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      final up = ParabolaBridge().updateChartMetadata(
        caseId: _caseId!,
        chartId: cid,
        subjectDesignation: desig,
        alertsOptIn: alertsOptIn,
      );
      ParabolaBridge().setChartAlertSubscription(
        caseId: _caseId!,
        chartId: cid,
        enabled: alertsOptIn,
      );
      if (up != null && mounted) {
        setState(() => _caseData = up);
      }
      NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);
    }
  }

  Future<void> _showChartContactEditorDialog(Map<String, dynamic> ch) async {
    if (_caseId == null || !ParabolaBridge.isAvailable) return;
    final cid = (ch['id'] as String?) ?? '';
    final existingMap = (ch['contactInfo'] as Map?)?.cast<String, dynamic>();
    final cur = existingMap != null
        ? ChartContactInfo.fromJson(existingMap)
        : const ChartContactInfo();

    final formCtrl = ContactInfoFormController()..populateFrom(cur);
    try {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            key: const Key('chart_contact_editor_dialog'),
            backgroundColor: AppTheme.surface,
            title: Text('Contact Info: ${ch['label'] ?? 'Subject'}',
                style: TextStyle(color: AppTheme.text, fontSize: 16)),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (_contactsCaps.canImport)
                          OutlinedButton.icon(
                            key: const Key('contact_import_os_btn'),
                            onPressed: () async {
                              final picked = await ParabolaPlatformService
                                  .instance
                                  .pickSystemContact();
                              if (picked == null || !ctx.mounted) return;
                              setDlg(() =>
                                  formCtrl.populateFromSystemContact(picked));
                            },
                            icon: const Icon(PIcons.contacts_outlined, size: 15),
                            label: Text(l10nOf(context).caseWsImportOsContact),
                          ),
                        if (_contactsCaps.canExport)
                          OutlinedButton.icon(
                            key: const Key('contact_export_os_btn'),
                            onPressed: () async {
                              final info = formCtrl.toContactInfo().toJson();
                              if ((info['fullName'] ?? '').toString().isEmpty) {
                                info['fullName'] =
                                    (ch['label'] as String?) ??
                                        'PARABOLA Subject';
                              }
                              final ok = await ParabolaPlatformService.instance
                                  .exportToSystemContacts(info);
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(ok
                                        ? l10nOf(context).caseWsContactExported
                                        : l10nOf(context).caseWsContactExportFailed),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(PIcons.person_add_alt_1_outlined,
                                size: 15),
                            label: Text(l10nOf(context).caseWsExportToContacts),
                          ),
                        OutlinedButton.icon(
                          key: const Key('contact_export_vcf_btn'),
                          onPressed: () => Navigator.pop(ctx, 'export_vcf'),
                          icon:
                              const Icon(PIcons.contact_page_outlined, size: 15),
                          label: Text(l10nOf(context).caseWsExportVcf),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ContactInfoFormFields(
                      controller: formCtrl,
                      compactStyle: true,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(l10nOf(context).actionCancel)),
              ElevatedButton(
                key: const Key('contact_editor_save_btn'),
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: Text(l10nOf(context).caseWsSaveContact),
              ),
            ],
          ),
        ),
      );

      if ((action == 'save' || action == 'export_vcf') && mounted) {
        final info = formCtrl.toContactInfo();
        final up = ParabolaBridge().updateChartMetadata(
          caseId: _caseId!,
          chartId: cid,
          contactInfo: info.isEmpty ? null : info,
          clearContactInfo: info.isEmpty,
        );
        if (up != null && mounted) {
          setState(() => _caseData = up);
        }
        if (action == 'export_vcf') {
          final vcf = ParabolaBridge().exportChartVCard(
            caseId: _caseId!,
            chartId: cid,
          );
          if (vcf.isNotEmpty) {
            final tmp = Directory.systemTemp.createTempSync('parabola_vcf_');
            try {
              final safeName = ((ch['label'] as String?) ?? 'contact')
                  .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
              final f =
                  File('${tmp.path}${Platform.pathSeparator}$safeName.vcf');
              await f.writeAsString(vcf);
              await ParabolaPlatformService.instance.saveBackupDocument(
                sourcePath: f.path,
                suggestedName: '$safeName.vcf',
              );
            } finally {
              try {
                if (tmp.existsSync()) tmp.deleteSync(recursive: true);
              } catch (_) {}
            }
          }
        }
      }
    } finally {
      formCtrl.dispose();
    }
  }

  Future<void> _importContactIntoCaseFlow() async {
    if (_caseId == null || !ParabolaBridge.isAvailable) return;
    if (_contactsCaps.canImport) {
      final picked = await ParabolaPlatformService.instance.pickSystemContact();
      if (picked != null) {
        final primaryId = (_primaryChart?['id'] as String?) ?? '';
        if (primaryId.isNotEmpty) {
          final ci = ChartContactInfo.fromJson(picked);
          final up = ParabolaBridge().updateChartMetadata(
            caseId: _caseId!,
            chartId: primaryId,
            contactInfo: ci,
          );
          if (up != null && mounted) {
            setState(() => _caseData = up);
          }
          return;
        }
      }
    }
    final files = await ParabolaPlatformService.instance.pickMediaFiles(
      allowMultiple: false,
      mimeTypes: const ['text/vcard', 'text/x-vcard', 'text/plain'],
    );
    if (files.isEmpty) return;
    final rawVcf = await File(files.first.path).readAsString();
    final updated = ParabolaBridge().importContactsVcf(
      vcfRaw: rawVcf,
      attachCaseId: _caseId,
    );
    if (updated.isNotEmpty && mounted) {
      setState(() => _caseData = updated.first);
    }
  }

  Widget _buildCalculationsTab() {
    if (_caseData?['isLocked'] == true) {
      return _buildLockedPlaceholderCard(
        scopeKind: 'case',
        caseId: _caseId ?? '',
        title: l10nOf(context).caseWsCalcLockedTitle,
        subtitle:
            l10nOf(context).caseWsCalcLockedSubtitle,
      );
    }
    final devEnabled = AppThemeController.instance.developerOptionsEnabled;
    final calcs = _calculations;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10nOf(context).caseWsCalcHeading(calcs.length),
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                  ),
                ),
              ),
              if (devEnabled)
                ElevatedButton.icon(
                  key: const Key('case_new_calculation_btn'),
                  onPressed: () {
                    Navigator.pushNamed(
                      context,
                      '/developer_console',
                      arguments: {
                        'initialTab': 1,
                        if (_caseId != null) 'caseId': _caseId,
                      },
                    ).then((_) {
                      if (mounted) _loadCase();
                    });
                  },
                  icon: const Icon(PIcons.code_rounded, size: 16),
                  label: Text(l10nOf(context).caseWsNewCalculation),
                ),
            ],
          ),
        ),
        Expanded(
          child: calcs.isEmpty
              ? Center(
                  child: Text(
                    devEnabled
                        ? l10nOf(context).caseWsNoCalcsPowerGlove
                        : l10nOf(context).caseWsNoCalcs,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: calcs.length,
                  itemBuilder: (context, idx) {
                    final calc = calcs[idx];
                    final calcId = '${calc['id']}';
                    final isFocused = _focusCalculationId == calcId;
                    final locked = calc['isLocked'] == true;
                    final encrypted = calc['isEncrypted'] == true;
                    final sections = ((calc['sections'] as List?) ?? const [])
                        .whereType<Map>()
                        .map((e) => e.cast<String, dynamic>())
                        .toList();

                    if (locked) {
                      return Card(
                        key: Key('calc_card_$calcId'),
                        child: ListTile(
                          leading:
                              Icon(PIcons.lock_rounded, color: AppTheme.warning),
                          title: Text('${calc['title']}'),
                          subtitle: Text(
                            l10nOf(context).caseWsCalcLocked,
                          ),
                          trailing: ElevatedButton(
                            onPressed: () => _showItemSecurityDialog(
                              scopeKind: 'calculation',
                              caseId: _caseId!,
                              itemId: calcId,
                              label: '${calc['title']}',
                              isEncrypted: true,
                              isLocked: true,
                            ),
                            child: Text(l10nOf(context).caseWsUnlock),
                          ),
                        ),
                      );
                    }

                    return Card(
                      key: Key('calc_card_$calcId'),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isFocused ? AppTheme.primary : AppTheme.border,
                          width: isFocused ? 2 : 1,
                        ),
                      ),
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(PIcons.calculate_outlined,
                                    color: AppTheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${calc['title']}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.text,
                                          fontSize: 15,
                                        ),
                                      ),
                                      Text(
                                        '${calc['format']} • ${calc['hitCount'] ?? 0} hits • ${calc['stepsEvaluated'] ?? 0} steps • ${calc['durationMs'] ?? 0} ms',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _itemSecurityIconButton(
                                  scopeKind: 'calculation',
                                  itemId: calcId,
                                  label: '${calc['title']}',
                                  isEncrypted: encrypted,
                                  isLocked: false,
                                  encryptTooltip: l10nOf(context).caseWsEncryptCalc,
                                  manageTooltip: l10nOf(context).caseWsManageEncryption,
                                  iconColor: AppTheme.secondary,
                                  size: 18,
                                  compact: false,
                                ),
                                IconButton(
                                  key: Key('case_calc_print_$calcId'),
                                  tooltip: l10nOf(context).printAction,
                                  icon: Icon(PIcons.print_rounded, size: 18, color: AppTheme.primary),
                                  onPressed: () => showPrintSheet(context, (l) => calculationJob(l, calc)),
                                ),
                                IconButton(
                                  tooltip: l10nOf(context).caseWsExportCalc,
                                  icon: Icon(PIcons.ios_share_rounded,
                                      size: 18, color: AppTheme.primary),
                                  onPressed: () => showExportAndSendSheet(
                                    context,
                                    printJob: (l) => calculationJob(l, calc),
                                    artifactKind: 'calculation',
                                    title: '${calc['title']}',
                                    caseId: _caseId,
                                    itemId: calcId,
                                    calculationRecord: calc,
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10nOf(context).caseWsMoveCalcToBin,
                                  icon: Icon(PIcons.delete_outline,
                                      size: 18, color: AppTheme.error),
                                  onPressed: () {
                                    final updated = ParabolaBridge()
                                        .deleteCaseCalculation(
                                      caseId: _caseId!,
                                      calcId: calcId,
                                    );
                                    if (updated != null && mounted) {
                                      setState(() {
                                        _caseData = updated;
                                        _syncTabController();
                                      });
                                    }
                                  },
                                ),
                              ],
                            ),
                            if ((calc['summary'] as String?)?.isNotEmpty == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '${calc['summary']}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.text,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.background.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: SelectableText(
                                '${calc['scriptSource'] ?? ''}',
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 11),
                              ),
                            ),
                            for (final sec in sections) ...[
                              const SizedBox(height: 10),
                              Text(
                                '${sec['heading']} (${(sec['rows'] as List?)?.length ?? 0})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: AppTheme.secondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              for (final row in ((sec['rows'] as List?) ??
                                      const [])
                                  .whereType<Map>()
                                  .take(25))
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 2),
                                  child: Text(
                                    '• ${row['peakUtc'] ?? row['label'] ?? ''}'
                                    '${row['startUtc'] != null ? ' [${row['startUtc']} -> ${row['endUtc'] ?? ''}]' : ''}'
                                    '${row['tightestOrbDeg'] != null ? ' (orb ${(row['tightestOrbDeg'] as num).toStringAsFixed(3)}°)' : ''}'
                                    '${(row['cells'] is Map && (row['cells'] as Map).isNotEmpty) ? ' ${row['cells']}' : ''}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textMuted,
                                    ),
                                  ),
                                ),
                            ],
                            if (devEnabled) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () {
                                    Navigator.pushNamed(
                                      context,
                                      '/developer_console',
                                      arguments: {
                                        'initialTab': 1,
                                        'initialScript': calc['scriptSource'],
                                        'caseId': _caseId,
                                      },
                                    ).then((_) {
                                      if (mounted) _loadCase();
                                    });
                                  },
                                  icon: const Icon(PIcons.edit_note_rounded,
                                      size: 16),
                                  label: Text(l10nOf(context).caseWsRerunPowerGlove),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
