import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/case_tab_session.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/chart_case_actions_sheet.dart';
import 'chart_view_screen.dart';
import '../icons/parabola_icons.dart';

/// Multi-tabbed Chart Workspace used on both mobile and desktop.
/// Hosts 1..N open charts inside a Case (or a scratch unattached session),
/// keeping every tab's winding position, timeline lens, and zoom state alive
/// in an `IndexedStack`.
class TabbedChartWorkspaceScreen extends StatefulWidget {
  final Map<String, dynamic>? initialRouteArgs;

  const TabbedChartWorkspaceScreen({super.key, this.initialRouteArgs});

  @override
  State<TabbedChartWorkspaceScreen> createState() =>
      _TabbedChartWorkspaceScreenState();
}

class _TabbedChartWorkspaceScreenState
    extends State<TabbedChartWorkspaceScreen> {
  final CaseTabSessionManager _session = CaseTabSessionManager.instance;
  bool _seededFromRoute = false;
  String? _sessionCaseId;
  String? _sessionCaseTitle;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seededFromRoute) return;
    _seededFromRoute = true;

    final rawArgs = widget.initialRouteArgs ??
        ModalRoute.of(context)?.settings.arguments;
    final args = rawArgs is Map ? rawArgs.cast<String, dynamic>() : const <String, dynamic>{};

    _sessionCaseId = (args['caseId'] as String?)?.trim();
    if (_sessionCaseId != null && _sessionCaseId!.isEmpty) {
      _sessionCaseId = null;
    }
    _sessionCaseTitle = (args['caseTitle'] as String?)?.trim();

    final initialChart = args['initialChartArgs'];
    if (initialChart is Map) {
      _session.openOrFocusTab(
        caseId: _sessionCaseId,
        caseTitle: _sessionCaseTitle,
        chartArgs: initialChart.cast<String, dynamic>(),
      );
    }

    final extraCharts = args['seedCharts'];
    if (extraCharts is List) {
      for (final raw in extraCharts.whereType<Map>()) {
        final m = raw.cast<String, dynamic>();
        _session.openOrFocusTab(
          caseId: _sessionCaseId,
          caseTitle: _sessionCaseTitle,
          chartArgs: m,
        );
      }
    }

    final focusTabId = args['focusTabId'] as String?;
    final currentTabs = _session.tabsFor(_sessionCaseId);
    if (focusTabId != null && currentTabs.isNotEmpty) {
      final idx = currentTabs.indexWhere((t) => t.tabId == focusTabId);
      if (idx >= 0) {
        _session.setActiveIndex(_sessionCaseId, idx);
      }
    }
  }

  Future<void> _showAddTabSheet() async {
    final l10n = l10nOf(context);
    final caseCharts = <Map<String, dynamic>>[];
    if (_sessionCaseId != null && ParabolaBridge.isAvailable) {
      try {
        final detail = ParabolaBridge().getCase(_sessionCaseId!);
        final list = (detail?['charts'] as List?)
                ?.whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList() ??
            const [];
        caseCharts.addAll(list);
      } catch (_) {}
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.72,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.chartTabsOpenNewTitle,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    key: const Key('tab_add_now_sky_btn'),
                    leading: Icon(PIcons.public_rounded, color: AppTheme.primary),
                    title: Text(l10n.chartTabsCurrentSkyNow),
                    subtitle: Text(
                      _sessionCaseId != null
                          ? l10n.chartTabsCurrentSkyCaseHint
                          : l10n.chartTabsCurrentSkyScratchHint,
                      style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      final nowJd = nowUtcJd();
                      final loc = UserLocationService.instance.currentLocation;
                      _session.openOrFocusTab(
                        caseId: _sessionCaseId,
                        caseTitle: _sessionCaseTitle,
                        isSaved: false,
                        forceNewTab: true,
                        chartArgs: {
                          'label': loc.isFallback
                              ? 'Current Sky Tab'
                              : 'Here & Now • ${loc.locationName}',
                          'type': 'transit',
                          'hasLocation': true,
                          'location': loc.locationName,
                          'timezone': loc.timezone,
                          'chartData': {
                            'jdUt': nowJd,
                            'lat': loc.lat,
                            'lon': loc.lon,
                            'timezone': loc.timezone,
                            'hsys': 'W',
                          },
                        },
                      );
                    },
                  ),
                  ListTile(
                    key: const Key('tab_add_mass_import_btn'),
                    leading: Icon(PIcons.auto_awesome_rounded,
                        color: AppTheme.secondary),
                    title: Text(l10n.chartTabsMassImport),
                    subtitle: Text(
                      l10n.chartTabsMassImportHint,
                      style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      Navigator.pushNamed(
                        context,
                        '/mass_import',
                        arguments: {
                          if (_sessionCaseId != null)
                            'targetCaseId': _sessionCaseId,
                          if (_sessionCaseTitle != null)
                            'targetCaseTitle': _sessionCaseTitle,
                        },
                      );
                    },
                  ),
                  if (caseCharts.isNotEmpty) ...[
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        l10n.chartTabsChartsInCase,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    ...caseCharts.map((ch) {
                      final cid = ch['id'] as String? ?? '';
                      final title = (ch['label'] as String?) ?? 'Chart';
                      final hasLoc = ch['locationKnown'] != false &&
                          ch['lat'] != null &&
                          ch['lon'] != null;
                      return ListTile(
                        dense: true,
                        leading: Icon(PIcons.album_outlined,
                            size: 18, color: AppTheme.primary),
                        title: Text(title, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${ch['dateDisplay'] ?? ''} • ${ch['role'] ?? 'natal'}',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted),
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _session.openOrFocusTab(
                            caseId: _sessionCaseId,
                            caseTitle: _sessionCaseTitle,
                            chartId: cid,
                            label: title,
                            isSaved: true,
                            chartArgs: {
                              'caseId': _sessionCaseId,
                              'caseTitle': _sessionCaseTitle,
                              'chartId': cid,
                              'label': title,
                              'type': ch['role'] ?? 'natal',
                              'date': ch['dateDisplay'] ?? '',
                              'time': ch['timeDisplay'] ?? '',
                              'timezone': ch['timezone'] ?? 'UTC',
                              'location': ch['locationName'] ?? 'No Location',
                              'hasLocation': hasLoc,
                              'year': ch['year'],
                              'month': ch['month'],
                              'day': ch['day'],
                              'timeType': ch['timeType'],
                              'hsys': ch['hsys'] ?? 'W',
                              if (ch['siderealAyanamsa'] != null)
                                'siderealAyanamsa': ch['siderealAyanamsa'],
                              if (ch['zodiacMode'] != null) 'zodiacMode': ch['zodiacMode'],
                              if (ch['siderealConfig'] != null)
                                'siderealConfig': ch['siderealConfig'],
                              if (ch['roddenRating'] != null)
                                'roddenRating': ch['roddenRating'],
                              if (ch['sourceFormat'] != null)
                                'sourceFormat': ch['sourceFormat'],
                              'chartData': {
                                'jdUt': (ch['jdUt'] as num?)?.toDouble() ??
                                    2451545.0,
                                if (hasLoc) 'lat': (ch['lat'] as num).toDouble(),
                                if (hasLoc) 'lon': (ch['lon'] as num).toDouble(),
                                'hsys': ch['hsys'] ?? 'W',
                                if (ch['siderealAyanamsa'] != null)
                                  'siderealAyanamsa': ch['siderealAyanamsa'],
                                if (ch['siderealConfig'] != null)
                                  'siderealConfig': ch['siderealConfig'],
                              },
                            },
                          );
                        },
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTabSwitcherSheet(List<ChartTabEntry> tabs, int activeIdx) {
    final l10n = l10nOf(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(PIcons.tab_rounded, color: AppTheme.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.chartTabsOpenTabsTitle(tabs.length),
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: tabs.length,
                  itemBuilder: (_, i) {
                    final t = tabs[i];
                    final selected = i == activeIdx;
                    return ListTile(
                      selected: selected,
                      selectedTileColor: AppTheme.primary.withValues(alpha: 0.12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      leading: Icon(
                        t.isSaved
                            ? PIcons.bookmark_rounded
                            : PIcons.bookmark_border_rounded,
                        color: t.isSaved ? AppTheme.primary : AppTheme.warning,
                        size: 19,
                      ),
                      title: Text(t.label, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        t.isSaved
                            ? l10n.chartTabsSavedIn(t.caseTitle ?? t.caseId ?? l10n.chartTabsCaseFallback)
                            : l10n.chartTabsUnsavedTab,
                        style:
                            TextStyle(fontSize: 11, color: AppTheme.textMuted),
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: l10n.chartTabsCloseTab,
                        icon: const Icon(PIcons.close_rounded, size: 18),
                        onPressed: () {
                          _session.closeTab(_sessionCaseId, t.tabId);
                          Navigator.pop(ctx);
                          if (_session.tabsFor(_sessionCaseId).isEmpty &&
                              mounted) {
                            Navigator.maybePop(context);
                          }
                        },
                      ),
                      onTap: () {
                        _session.setActiveIndex(_sessionCaseId, i);
                        Navigator.pop(ctx);
                      },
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

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final tabs = _session.tabsFor(_sessionCaseId);
    final activeIdx = _session.activeIndexFor(_sessionCaseId);
    final activeTab = tabs.isNotEmpty ? tabs[activeIdx] : null;

    return Scaffold(
      key: const Key('tabbed_chart_workspace_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              activeTab?.label ?? (_sessionCaseTitle ?? l10n.chartTabsTitle),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              _sessionCaseId != null
                  ? l10n.chartTabsCaseSubtitle('${_sessionCaseTitle ?? _sessionCaseId}')
                  : l10n.chartTabsScratchWorkspace,
              style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          if (activeTab != null)
            IconButton(
              key: const Key('tab_workspace_attach_btn'),
              tooltip: activeTab.isSaved
                  ? l10n.chartTabsMoveAttach
                  : l10n.chartTabsSaveToCase,
              icon: Icon(
                activeTab.isSaved
                    ? PIcons.folder_shared_rounded
                    : PIcons.bookmark_add_rounded,
                color: activeTab.isSaved ? AppTheme.primary : AppTheme.warning,
              ),
              onPressed: () async {
                final tabBefore = activeTab;
                await showSaveOrAttachChartSheet(
                  context,
                  chartArgs: tabBefore.chartArgs,
                  currentCaseId: tabBefore.caseId,
                  currentCaseTitle: tabBefore.caseTitle,
                  currentChartId: tabBefore.chartId,
                  tabId: tabBefore.tabId,
                  onChanged: () {
                    // Follow tab if it moved to another case & this session emptied.
                    if (_session.tabsFor(_sessionCaseId).isEmpty) {
                      for (final cId in [
                        null,
                        ...((ParabolaBridge.isAvailable
                                ? ParabolaBridge().listCases()
                                : const <Map<String, dynamic>>[])
                            .map((c) => c['id'] as String?)),
                      ]) {
                        final list = _session.tabsFor(cId);
                        if (list.any((t) => t.tabId == tabBefore.tabId)) {
                          _sessionCaseId = cId;
                          _sessionCaseTitle = list.first.caseTitle;
                          break;
                        }
                      }
                    }
                  },
                );
              },
            ),
          IconButton(
            key: const Key('case_chart_tab_switcher_btn'),
            tooltip: l10n.chartTabsSwitchTooltip(tabs.length),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(PIcons.layers_rounded),
                Positioned(
                  right: -5,
                  top: -4,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${tabs.length}',
                      style: TextStyle(
                        color: AppTheme.background,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            onPressed: tabs.isEmpty
                ? null
                : () => _showTabSwitcherSheet(tabs, activeIdx),
          ),
          IconButton(
            key: const Key('case_chart_add_tab_btn'),
            tooltip: l10n.chartTabsOpenNewTooltip,
            icon: const Icon(PIcons.add_box_outlined),
            onPressed: _showAddTabSheet,
          ),
        ],
        bottom: tabs.isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Container(
                  key: const Key('case_chart_tab_strip'),
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.background.withValues(alpha: 0.5),
                    border: Border(
                      top: BorderSide(color: AppTheme.border),
                      bottom: BorderSide(color: AppTheme.border),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      children: [
                        for (int idx = 0; idx < tabs.length; idx++) ...[
                          if (idx > 0) const SizedBox(width: 6),
                          Builder(builder: (_) {
                            final t = tabs[idx];
                            final selected = idx == activeIdx;
                            return Material(
                              color: selected
                                  ? AppTheme.primary.withValues(alpha: 0.18)
                                  : AppTheme.surface,
                              borderRadius: BorderRadius.circular(16),
                              child: InkWell(
                                key: Key('case_chart_tab_${t.tabId}'),
                                borderRadius: BorderRadius.circular(16),
                                onTap: () =>
                                    _session.setActiveIndex(_sessionCaseId, idx),
                                child: Container(
                                  padding:
                                      const EdgeInsets.only(left: 10, right: 4),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: selected
                                          ? AppTheme.primary
                                          : AppTheme.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: t.isSaved
                                              ? AppTheme.primary
                                              : AppTheme.warning,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                            maxWidth: 140),
                                        child: Text(
                                          t.label,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: selected
                                                ? AppTheme.primaryText
                                                : AppTheme.text,
                                            fontSize: 12,
                                            fontWeight: selected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      InkWell(
                                        key: Key('close_tab_${t.tabId}'),
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () {
                                          _session.closeTab(
                                              _sessionCaseId, t.tabId);
                                          if (_session
                                                  .tabsFor(_sessionCaseId)
                                                  .isEmpty &&
                                              mounted) {
                                            Navigator.maybePop(context);
                                          }
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            PIcons.close_rounded,
                                            size: 14,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
      body: tabs.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PIcons.tab_unselected_rounded,
                      size: 42, color: AppTheme.textMuted),
                  const SizedBox(height: 10),
                  Text(
                    l10n.chartTabsNoneOpen,
                    style: TextStyle(color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _showAddTabSheet,
                    icon: const Icon(PIcons.add_rounded, size: 18),
                    label: Text(l10n.chartTabsOpenTab),
                  ),
                ],
              ),
            )
          : IndexedStack(
              index: activeIdx.clamp(0, tabs.length - 1),
              children: tabs
                  .map(
                    (tab) => ChartViewScreen(
                      key: ValueKey('tab_view_${tab.tabId}'),
                      initialArgs: tab.chartArgs,
                      embeddedInTabHost: true,
                      tabId: tab.tabId,
                      onAttachmentChanged: () {
                        if (!mounted) return;
                        if (_session.tabsFor(_sessionCaseId).isEmpty) {
                          final remainingScratch = _session.tabsFor(null);
                          if (remainingScratch.any((t) => t.tabId == tab.tabId)) {
                            _sessionCaseId = null;
                            _sessionCaseTitle = null;
                          }
                        }
                        setState(() {});
                      },
                    ),
                  )
                  .toList(),
            ),
    );
  }
}
