import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/generated/app_localizations.dart';
import '../theme.dart';
import 'platform_service.dart';
import 'user_location_service.dart';

class WorkspaceEpochSignal {
  final double jdUt;
  final String? sourceTabId;
  final int seq;

  const WorkspaceEpochSignal({
    required this.jdUt,
    this.sourceTabId,
    required this.seq,
  });
}

class WorkspaceTab {
  final String id;
  String kind;
  String title;
  String? subtitle;
  String route;
  Map<String, dynamic>? args;
  bool pinned;
  String? groupLabel;
  String? groupColorHex;
  bool linkedTime;
  final GlobalKey<NavigatorState> navigatorKey;
  final HeroController heroController;

  WorkspaceTab({
    required this.id,
    this.kind = 'chart',
    required this.title,
    this.subtitle,
    required this.route,
    Map<String, dynamic>? args,
    this.pinned = false,
    this.groupLabel,
    this.groupColorHex,
    this.linkedTime = false,
    GlobalKey<NavigatorState>? navigatorKey,
    HeroController? heroController,
  })  : args = args != null ? Map<String, dynamic>.from(args) : null,
        navigatorKey = navigatorKey ?? GlobalKey<NavigatorState>(),
        heroController = heroController ?? HeroController();

  bool get isChartLike =>
      route == '/chart_view' ||
      kind == 'chart' ||
      kind == 'biwheel' ||
      (args?['chartData'] is Map);

  double? get jdUt {
    final a = args;
    if (a == null) return null;
    if (a['chartData'] is Map && (a['chartData'] as Map)['jdUt'] is num) {
      return ((a['chartData'] as Map)['jdUt'] as num).toDouble();
    }
    if (a['jdUt'] is num) return (a['jdUt'] as num).toDouble();
    if (a['jd_ut'] is num) return (a['jd_ut'] as num).toDouble();
    return null;
  }

  static dynamic _sanitizeJson(dynamic v) {
    if (v == null || v is bool || v is num || v is String) return v;
    if (v is List) return v.map(_sanitizeJson).toList();
    if (v is Map) {
      final out = <String, dynamic>{};
      v.forEach((k, val) {
        if (k is String) {
          out[k] = _sanitizeJson(val);
        }
      });
      return out;
    }
    return null;
  }

  SavedWorkspaceTabConfig toSavedConfig() {
    String encoded = '';
    if (args != null && args!.isNotEmpty) {
      try {
        final clean = _sanitizeJson(args);
        if (clean is Map) {
          encoded = jsonEncode(clean);
        }
      } catch (_) {}
    }
    return SavedWorkspaceTabConfig(
      id: id,
      kind: kind,
      title: title,
      route: route,
      argsJson: encoded,
      pinned: pinned,
      groupId: groupLabel,
      groupColor: groupColorHex,
      linkedTime: linkedTime,
    );
  }

  static WorkspaceTab fromSavedConfig(SavedWorkspaceTabConfig cfg) {
    Map<String, dynamic>? parsedArgs;
    if (cfg.argsJson.trim().isNotEmpty) {
      try {
        final raw = jsonDecode(cfg.argsJson);
        if (raw is Map) {
          parsedArgs = raw.cast<String, dynamic>();
        }
      } catch (_) {}
    }
    return WorkspaceTab(
      id: cfg.id,
      kind: cfg.kind,
      title: cfg.title,
      route: cfg.route,
      args: parsedArgs,
      pinned: cfg.pinned,
      groupLabel: cfg.groupId,
      groupColorHex: cfg.groupColor,
      linkedTime: cfg.linkedTime,
    );
  }
}

/// Browser-grade multi-tab and split-pane session controller for PARABOLA.
/// Keeps every tab's independent nested [Navigator] stack alive and persists
/// tab sessions to Rust `ui_preferences.json` via [AppThemeController].
class WorkspaceTabManager extends ChangeNotifier {
  WorkspaceTabManager._();
  static final WorkspaceTabManager instance = WorkspaceTabManager._();

  static const List<String> kGroupColorPalette = [
    '#0A84FF', // Sapphire
    '#30D158', // Emerald
    '#FF9F0A', // Amber
    '#BF5AF2', // Amethyst
    '#64D2FF', // Cyan
    '#FF375F', // Ruby
  ];

  final List<WorkspaceTab> _tabs = <WorkspaceTab>[];
  final List<WorkspaceTab> _recentlyClosed = <WorkspaceTab>[];
  int _activeIndex = 0;
  int _nextId = 1;
  int _epochSeq = 0;
  bool _initialized = false;
  bool _isSecondaryWindow = false;
  bool _splitViewEnabled = false;
  int? _secondarySplitIndex;
  double _splitRatio = 0.50;

  final ValueNotifier<WorkspaceEpochSignal?> epochBus =
      ValueNotifier<WorkspaceEpochSignal?>(null);

  List<WorkspaceTab> get tabs => List.unmodifiable(_tabs);
  List<WorkspaceTab> get recentlyClosed => List.unmodifiable(_recentlyClosed);
  int get activeIndex =>
      _tabs.isEmpty ? 0 : _activeIndex.clamp(0, _tabs.length - 1);
  WorkspaceTab? get activeTab => _tabs.isEmpty ? null : _tabs[activeIndex];
  bool get isInitialized => _initialized;
  bool get isSecondaryWindow => _isSecondaryWindow;
  bool get splitViewEnabled => _splitViewEnabled && _tabs.length >= 2;
  int? get secondarySplitIndex {
    if (!splitViewEnabled) return null;
    if (_secondarySplitIndex == null ||
        _secondarySplitIndex! < 0 ||
        _secondarySplitIndex! >= _tabs.length ||
        _secondarySplitIndex == activeIndex) {
      return activeIndex == 0 ? 1 : 0;
    }
    return _secondarySplitIndex;
  }

  WorkspaceTab? get secondarySplitTab {
    final idx = secondarySplitIndex;
    if (idx == null || idx < 0 || idx >= _tabs.length) return null;
    return _tabs[idx];
  }

  double get splitRatio => _splitRatio;

  String _allocId() => 'wt_${_nextId++}';

  static String inferKindForRoute(String route, [Map<String, dynamic>? args]) {
    if (args != null && args['biwheelOuterChart'] is Map) return 'biwheel';
    switch (route) {
      case '/':
        return 'home';
      case '/new_tab':
        return 'new_tab';
      case '/chart_view':
      case '/tabbed_charts':
        return 'chart';
      case '/case_workspace':
        return 'case';
      case '/planetarium':
        return 'planetarium';
      case '/timeline':
        return 'timeline';
      case '/pattern_search':
        return 'patterns';
      case '/knowledgebase':
        return 'knowledge';
      case '/sidereal_observatory':
        return 'sidereal';
      case '/mass_import':
        return 'import';
      default:
        return 'tool';
    }
  }

  static String inferTitleForRoute(String route, [Map<String, dynamic>? args]) {
    if (args != null) {
      final candidate = resolveChartTitle(args, fallback: '');
      if (candidate.isNotEmpty) return candidate;
    }
    switch (route) {
      case '/':
        return 'Cases';
      case '/new_tab':
        return 'New Tab';
      case '/chart_view':
        return 'Chart';
      case '/case_workspace':
        return 'Case';
      case '/planetarium':
        return 'Planetarium';
      case '/timeline':
        return 'Timeline';
      case '/pattern_search':
        return 'Pattern Search';
      case '/knowledgebase':
        return 'Knowledgebase';
      case '/sidereal_observatory':
        return 'Sidereal Lab';
      case '/mass_import':
        return 'Mass Import';
      case '/year_ephemeris':
        return 'Year Ephemeris';
      case '/zr_view':
        return 'Zodiacal Releasing';
      case '/progressions':
        return 'Progressions & Solar Arc';
      case '/acg_view':
        return 'Astrocartography';
      case '/lunations_view':
        return 'Lunations';
      case '/sky_calendar':
        return 'Sky Calendar';
      case '/almanac':
        return 'Almanac';
      case '/stargazing':
        return 'Stargazing';
      case '/appearance':
        return 'Appearance';
      case '/chart_defaults':
        return 'Chart Defaults';
      case '/backup':
        return 'Backup & Sync';
      default:
        return 'PARABOLA';
    }
  }

  /// Tab titles are stored in English (they persist across sessions and
  /// languages); this maps the built-in ones to the app language for display.
  /// Custom titles (chart and case names) pass through unchanged.
  static String displayTitle(AppLocalizations l10n, String title) {
    switch (title) {
      case 'Cases':
        return l10n.navCases;
      case 'New Tab':
        return l10n.shellTabNewTab;
      case 'Chart':
        return l10n.shellTabChart;
      case 'Case':
        return l10n.shellTabCase;
      case 'Planetarium':
        return l10n.shellTabPlanetarium;
      case 'Timeline':
        return l10n.shellTabTimeline;
      case 'Pattern Search':
        return l10n.shellTabPatternSearch;
      case 'Knowledgebase':
        return l10n.navKnowledgebase;
      case 'Sidereal Lab':
        return l10n.shellTabSiderealLab;
      case 'Mass Import':
        return l10n.shellTabMassImport;
      case 'Year Ephemeris':
        return l10n.shellTabYearEphemeris;
      case 'Zodiacal Releasing':
        return l10n.shellTabZodiacalReleasing;
      case 'Progressions & Solar Arc':
        return l10n.progTitle;
      case 'Astrocartography':
        return l10n.shellTabAstrocartography;
      case 'Lunations':
        return l10n.shellTabLunations;
      case 'Sky Calendar':
        return l10n.shellTabSkyCalendar;
      case 'Almanac':
        return l10n.almTitle;
      case 'Stargazing':
        return l10n.stargazeTitle;
      case 'Appearance':
        return l10n.shellTabAppearance;
      case 'Chart Defaults':
        return l10n.shellTabChartDefaults;
      case 'Backup & Sync':
        return l10n.shellTabBackupSync;
      default:
        return title;
    }
  }

  @visibleForTesting
  void resetForTest() {
    _tabs.clear();
    _recentlyClosed.clear();
    _activeIndex = 0;
    _nextId = 1;
    _epochSeq = 0;
    _initialized = false;
    _isSecondaryWindow = false;
    _splitViewEnabled = false;
    _secondarySplitIndex = null;
    _splitRatio = 0.50;
    epochBus.value = null;
    notifyListeners();
  }

  void ensureInitialized({
    StartupWindowSpec? startupSpec,
    bool force = false,
  }) {
    if (_initialized && !force) return;
    _initialized = true;
    _tabs.clear();
    _splitViewEnabled = false;
    _secondarySplitIndex = null;

    if (startupSpec != null &&
        (startupSpec.isSecondaryWindow ||
            startupSpec.route != null ||
            startupSpec.args != null)) {
      _isSecondaryWindow = true;
      final r = (startupSpec.route?.trim().isNotEmpty == true)
          ? startupSpec.route!.trim()
          : '/';
      final t = (startupSpec.title?.trim().isNotEmpty == true)
          ? startupSpec.title!.trim()
          : inferTitleForRoute(r, startupSpec.args);
      _tabs.add(
        WorkspaceTab(
          id: _allocId(),
          kind: inferKindForRoute(r, startupSpec.args),
          title: t,
          route: r,
          args: startupSpec.args,
        ),
      );
      _activeIndex = 0;
      notifyListeners();
      return;
    }

    _isSecondaryWindow = false;
    final prefs = AppThemeController.instance.workspacePreferences;
    if (prefs.reopenTabsOnStartup && prefs.savedTabs.isNotEmpty) {
      for (final saved in prefs.savedTabs) {
        final tab = WorkspaceTab.fromSavedConfig(saved);
        if (tab.id.startsWith('wt_')) {
          final parsed = int.tryParse(tab.id.substring(3));
          if (parsed != null && parsed >= _nextId) {
            _nextId = parsed + 1;
          }
        }
        _tabs.add(tab);
      }
      _sortPinnedFirst();
      _activeIndex = prefs.activeTabIndex.clamp(0, _tabs.length - 1);
    }

    if (_tabs.isEmpty) {
      _tabs.add(
        WorkspaceTab(
          id: _allocId(),
          kind: 'home',
          title: 'Cases',
          route: '/',
          pinned: true,
        ),
      );
      _activeIndex = 0;
    }
    notifyListeners();
  }

  WorkspaceTab _detachedSnapshot(WorkspaceTab src) => WorkspaceTab(
        id: src.id,
        kind: src.kind,
        title: src.title,
        subtitle: src.subtitle,
        route: src.route,
        args: src.args,
        pinned: src.pinned,
        groupLabel: src.groupLabel,
        groupColorHex: src.groupColorHex,
        linkedTime: src.linkedTime,
      );

  void _restoreTabIndices(String? activeId, String? secondaryId) {
    if (_tabs.isEmpty) {
      _activeIndex = 0;
      _splitViewEnabled = false;
      _secondarySplitIndex = null;
      return;
    }
    if (activeId != null) {
      final idx = _tabs.indexWhere((t) => t.id == activeId);
      if (idx >= 0) _activeIndex = idx;
    }
    _activeIndex = _activeIndex.clamp(0, _tabs.length - 1);
    if (_tabs.length < 2) {
      _splitViewEnabled = false;
      _secondarySplitIndex = null;
    } else if (_secondarySplitIndex != null || secondaryId != null) {
      var secIdx = secondaryId == null
          ? _secondarySplitIndex!
          : _tabs.indexWhere((t) => t.id == secondaryId);
      if (secIdx < 0 || secIdx >= _tabs.length || secIdx == _activeIndex) {
        secIdx = _activeIndex == 0 ? 1 : 0;
      }
      _secondarySplitIndex = secIdx;
    }
  }

  void _sortPinnedFirst() {
    final activeId = activeTab?.id;
    final secondaryId = secondarySplitTab?.id;
    final pinned = _tabs.where((t) => t.pinned).toList();
    final unpinned = _tabs.where((t) => !t.pinned).toList();
    _tabs
      ..clear()
      ..addAll(pinned)
      ..addAll(unpinned);
    _restoreTabIndices(activeId, secondaryId);
  }

  void _persistSession() {
    if (_isSecondaryWindow) return;
    AppThemeController.instance.saveWorkspaceSession(
      _tabs.map((t) => t.toSavedConfig()).toList(),
      activeIndex,
    );
  }

  WorkspaceTab openTab({
    required String route,
    String? title,
    String? subtitle,
    String? kind,
    Map<String, dynamic>? args,
    bool forceNew = true,
    bool activate = true,
    bool pinned = false,
    String? groupLabel,
    String? groupColorHex,
    bool linkedTime = false,
  }) {
    if (!_initialized) ensureInitialized();
    final cleanRoute = route.trim().isEmpty ? '/' : route.trim();
    final effKind = kind ?? inferKindForRoute(cleanRoute, args);
    final effTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : inferTitleForRoute(cleanRoute, args);

    if (!forceNew) {
      final chartId = args?['chartId'];
      final caseId = args?['caseId'];
      final matchIdx = _tabs.indexWhere((t) {
        if (t.route != cleanRoute) return false;
        if (chartId != null) return t.args?['chartId'] == chartId;
        if (caseId != null && cleanRoute == '/case_workspace') {
          return t.args?['caseId'] == caseId;
        }
        return cleanRoute == '/' && t.args == null && args == null;
      });
      if (matchIdx >= 0) {
        final secId = secondarySplitTab?.id;
        if (activate) _activeIndex = matchIdx;
        _restoreTabIndices(_tabs[_activeIndex].id, secId);
        _persistSession();
        notifyListeners();
        return _tabs[matchIdx];
      }
    }

    final prevActiveId = activeTab?.id;
    final prevSecondaryId = secondarySplitTab?.id;
    final created = WorkspaceTab(
      id: _allocId(),
      kind: effKind,
      title: effTitle,
      subtitle: subtitle,
      route: cleanRoute,
      args: args,
      pinned: pinned,
      groupLabel: groupLabel,
      groupColorHex: groupColorHex,
      linkedTime: linkedTime,
    );

    if (pinned) {
      final insertAt = _tabs.lastIndexWhere((t) => t.pinned) + 1;
      _tabs.insert(insertAt, created);
    } else {
      final insertAt = (_tabs.isEmpty)
          ? 0
          : math.min(_tabs.length, activeIndex + 1);
      _tabs.insert(insertAt, created);
    }
    _restoreTabIndices(activate ? created.id : prevActiveId, prevSecondaryId);

    _persistSession();
    notifyListeners();
    return created;
  }

  WorkspaceTab openNewStartTab() => openTab(
        route: '/new_tab',
        kind: 'new_tab',
        title: 'New Tab',
        forceNew: true,
        activate: true,
      );

  void setActiveIndex(int index) {
    if (_tabs.isEmpty) return;
    final clamped = index.clamp(0, _tabs.length - 1);
    if (_activeIndex != clamped) {
      _activeIndex = clamped;
      _persistSession();
      notifyListeners();
    }
  }

  void closeTab(String tabId, {bool force = true}) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    final target = _tabs[idx];
    if (target.pinned && !force) return;

    final removed = _tabs.removeAt(idx);
    _recentlyClosed.insert(0, _detachedSnapshot(removed));
    if (_recentlyClosed.length > 15) {
      _recentlyClosed.removeRange(15, _recentlyClosed.length);
    }

    if (_tabs.isEmpty) {
      _tabs.add(
        WorkspaceTab(
          id: _allocId(),
          kind: 'home',
          title: 'Cases',
          route: '/',
        ),
      );
      _activeIndex = 0;
      _splitViewEnabled = false;
      _secondarySplitIndex = null;
    } else {
      if (_activeIndex >= _tabs.length) {
        _activeIndex = _tabs.length - 1;
      } else if (_activeIndex > idx) {
        _activeIndex -= 1;
      }
      if (_tabs.length < 2) {
        _splitViewEnabled = false;
        _secondarySplitIndex = null;
      } else if (_secondarySplitIndex != null) {
        if (_secondarySplitIndex == idx) {
          _secondarySplitIndex = _activeIndex == 0 ? 1 : 0;
        } else if (_secondarySplitIndex! > idx) {
          _secondarySplitIndex = _secondarySplitIndex! - 1;
        }
        _secondarySplitIndex = _secondarySplitIndex!.clamp(0, _tabs.length - 1);
      }
    }

    _persistSession();
    notifyListeners();
  }

  void closeOtherTabs(String keepTabId) {
    final kept = _tabs.where((t) => t.id == keepTabId || t.pinned).toList();
    if (kept.length == _tabs.length) return;
    final secondaryId = secondarySplitTab?.id;
    final closing = _tabs.where((t) => t.id != keepTabId && !t.pinned).toList();
    for (final c in closing.reversed) {
      _recentlyClosed.insert(0, _detachedSnapshot(c));
    }
    if (_recentlyClosed.length > 15) {
      _recentlyClosed.removeRange(15, _recentlyClosed.length);
    }
    _tabs
      ..clear()
      ..addAll(kept);
    _restoreTabIndices(keepTabId, secondaryId);
    _persistSession();
    notifyListeners();
  }

  WorkspaceTab? reopenLastClosedTab() {
    if (_recentlyClosed.isEmpty) return null;
    final restored = _recentlyClosed.removeAt(0);
    return openTab(
      route: restored.route,
      title: restored.title,
      subtitle: restored.subtitle,
      kind: restored.kind,
      args: restored.args,
      forceNew: true,
      activate: true,
      pinned: restored.pinned,
      groupLabel: restored.groupLabel,
      groupColorHex: restored.groupColorHex,
      linkedTime: restored.linkedTime,
    );
  }

  WorkspaceTab? duplicateTab(String tabId) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return null;
    final src = _tabs[idx];
    Map<String, dynamic>? clonedArgs;
    if (src.args != null) {
      try {
        final raw = jsonDecode(jsonEncode(WorkspaceTab._sanitizeJson(src.args)));
        if (raw is Map) clonedArgs = raw.cast<String, dynamic>();
      } catch (_) {
        clonedArgs = Map<String, dynamic>.from(src.args!);
      }
    }
    final secondaryId = secondarySplitTab?.id;
    final dup = WorkspaceTab(
      id: _allocId(),
      kind: src.kind,
      title: src.title,
      subtitle: src.subtitle,
      route: src.route,
      args: clonedArgs,
      pinned: false,
      groupLabel: src.groupLabel,
      groupColorHex: src.groupColorHex,
      linkedTime: src.linkedTime,
    );
    _tabs.insert(idx + 1, dup);
    _restoreTabIndices(dup.id, secondaryId);
    _persistSession();
    notifyListeners();
    return dup;
  }

  void togglePinTab(String tabId) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    _tabs[idx].pinned = !_tabs[idx].pinned;
    _sortPinnedFirst();
    _persistSession();
    notifyListeners();
  }

  void setTabGroup(
    String tabId, {
    String? groupLabel,
    String? groupColorHex,
  }) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    final cleanLabel = groupLabel?.trim();
    _tabs[idx].groupLabel =
        (cleanLabel == null || cleanLabel.isEmpty) ? null : cleanLabel;
    _tabs[idx].groupColorHex = _tabs[idx].groupLabel != null
        ? (groupColorHex ?? kGroupColorPalette[0])
        : null;
    _persistSession();
    notifyListeners();
  }

  void moveTab(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _tabs.length ||
        newIndex < 0 ||
        newIndex >= _tabs.length ||
        oldIndex == newIndex) {
      return;
    }
    final activeId = activeTab?.id;
    final secondaryId = secondarySplitTab?.id;
    final item = _tabs.removeAt(oldIndex);
    _tabs.insert(newIndex, item);
    if (activeId != null) {
      _activeIndex = _tabs.indexWhere((t) => t.id == activeId);
    }
    if (secondaryId != null) {
      final secIdx = _tabs.indexWhere((t) => t.id == secondaryId);
      _secondarySplitIndex = secIdx >= 0 ? secIdx : _secondarySplitIndex;
    }
    _persistSession();
    notifyListeners();
  }

  void toggleTabLinkedTime(String tabId) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    _tabs[idx].linkedTime = !_tabs[idx].linkedTime;
    _persistSession();
    notifyListeners();
  }

  void updateTabMetadata(
    String tabId, {
    String? title,
    String? subtitle,
    String? route,
    Map<String, dynamic>? args,
  }) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx < 0) return;
    bool changed = false;
    if (title != null && title.trim().isNotEmpty && _tabs[idx].title != title.trim()) {
      _tabs[idx].title = title.trim();
      changed = true;
    }
    if (subtitle != null && _tabs[idx].subtitle != subtitle) {
      _tabs[idx].subtitle = subtitle;
      changed = true;
    }
    if (route != null && route.trim().isNotEmpty && _tabs[idx].route != route.trim()) {
      _tabs[idx].route = route.trim();
      changed = true;
    }
    if (args != null) {
      _tabs[idx].args = Map<String, dynamic>.from(args);
      changed = true;
    }
    if (changed) {
      _persistSession();
      notifyListeners();
    }
  }

  void broadcastEpoch(double jdUt, {String? sourceTabId}) {
    if (!jdUt.isFinite) return;
    _epochSeq += 1;
    epochBus.value = WorkspaceEpochSignal(
      jdUt: jdUt,
      sourceTabId: sourceTabId,
      seq: _epochSeq,
    );
  }

  void toggleSplitView({int? secondaryIndex}) {
    if (_splitViewEnabled && secondaryIndex == null) {
      _splitViewEnabled = false;
      notifyListeners();
      return;
    }
    if (_tabs.length < 2) {
      openNewStartTab();
      _activeIndex = 0;
      _secondarySplitIndex = 1;
      _splitViewEnabled = true;
      notifyListeners();
      return;
    }
    _splitViewEnabled = true;
    if (secondaryIndex != null &&
        secondaryIndex >= 0 &&
        secondaryIndex < _tabs.length &&
        secondaryIndex != activeIndex) {
      _secondarySplitIndex = secondaryIndex;
    } else if (_secondarySplitIndex == null ||
        _secondarySplitIndex == activeIndex ||
        _secondarySplitIndex! >= _tabs.length) {
      _secondarySplitIndex = activeIndex == 0 ? 1 : 0;
    }
    notifyListeners();
  }

  void setSecondarySplitIndex(int index) {
    if (_tabs.length < 2) return;
    final clamped = index.clamp(0, _tabs.length - 1);
    if (clamped == activeIndex) return;
    _secondarySplitIndex = clamped;
    _splitViewEnabled = true;
    notifyListeners();
  }

  void setSplitRatio(double ratio) {
    final clamped = ratio.clamp(0.25, 0.75);
    if ((_splitRatio - clamped).abs() > 0.001) {
      _splitRatio = clamped;
      notifyListeners();
    }
  }

  void swapSplitPanes() {
    if (!splitViewEnabled) return;
    final pri = activeIndex;
    final sec = secondarySplitIndex;
    if (sec == null || pri == sec) return;
    _activeIndex = sec;
    _secondarySplitIndex = pri;
    _persistSession();
    notifyListeners();
  }

  WorkspaceTab? compareTabsInBiwheel(String tabIdA, String tabIdB) {
    final tabA = _tabs.where((t) => t.id == tabIdA).firstOrNull;
    final tabB = _tabs.where((t) => t.id == tabIdB).firstOrNull;
    if (tabA == null || tabB == null) return null;

    final fallbackLoc = UserLocationService.instance.currentLocation;
    final innerBase = Map<String, dynamic>.from(
      tabA.args ??
          {
            'location': fallbackLoc.locationName,
            'chartData': {
              'jdUt': nowUtcJd(),
              'lat': fallbackLoc.lat,
              'lon': fallbackLoc.lon,
            },
          },
    );
    innerBase.remove('biwheelOuterChart');

    final outerRaw = Map<String, dynamic>.from(
      tabB.args ??
          {
            'location': fallbackLoc.locationName,
            'chartData': {
              'jdUt': nowUtcJd(),
              'lat': fallbackLoc.lat,
              'lon': fallbackLoc.lon,
            },
          },
    );
    outerRaw.remove('biwheelOuterChart');
    outerRaw['label'] = tabB.title;

    final combinedTitle = '${tabA.title} × ${tabB.title}';
    final mergedArgs = <String, dynamic>{
      ...innerBase,
      'label': combinedTitle,
      'chartTitle': combinedTitle,
      'biwheelOuterChart': outerRaw,
    };

    return openTab(
      route: '/chart_view',
      kind: 'biwheel',
      title: combinedTitle,
      args: mergedArgs,
      forceNew: true,
      activate: true,
    );
  }

  Future<bool> popOutTabToNewWindow(
    String tabId, {
    bool closeSourceTab = false,
  }) async {
    final tab = _tabs.where((t) => t.id == tabId).firstOrNull;
    if (tab == null) return false;
    final ok = await ParabolaPlatformService.instance.openNewDesktopWindow(
      route: tab.route,
      title: tab.title,
      args: tab.args,
      caseId: tab.args?['caseId'] as String?,
      chartId: tab.args?['chartId'] as String?,
    );
    if (ok && closeSourceTab && _tabs.length > 1) {
      closeTab(tabId, force: true);
    }
    return ok;
  }
}
