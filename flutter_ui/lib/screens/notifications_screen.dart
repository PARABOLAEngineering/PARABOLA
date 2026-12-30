import 'package:flutter/material.dart';

import '../widgets/case_alerts_sheet.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/body_categories.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/app_feedback.dart';
import 'almanac_screen.dart' show kAlmanacJobs;

/// Bodies offered when configuring a transit watch. Names come from the core.
const List<int> kWatchBodyIds = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 10, 12, 15, 16, 17, 18, 19, 20,
];

const List<(double, String)> kWatchAspects = [
  (0.0, 'Conjunction'),
  (30.0, 'Semisextile'),
  (45.0, 'Semisquare'),
  (60.0, 'Sextile'),
  (72.0, 'Quintile'),
  (90.0, 'Square'),
  (120.0, 'Trine'),
  (135.0, 'Sesquiquadrate'),
  (144.0, 'Biquintile'),
  (150.0, 'Quincunx'),
  (180.0, 'Opposition'),
];

const List<String> kWatchSignNames = [
  'Aries', 'Taurus', 'Gemini', 'Cancer', 'Leo', 'Virgo',
  'Libra', 'Scorpio', 'Sagittarius', 'Capricorn', 'Aquarius', 'Pisces',
];

/// Fallback names keep the configurator usable before the core answers, and
/// in tests that swap out the native catalog.
const Map<int, String> kWatchBodyFallbackNames = {
  0: 'Sun', 1: 'Moon', 2: 'Mercury', 3: 'Venus', 4: 'Mars',
  5: 'Jupiter', 6: 'Saturn', 7: 'Uranus', 8: 'Neptune', 9: 'Pluto',
  10: 'Mean Node', 11: 'True Node', 12: 'Chiron', 15: 'Lilith',
  16: 'Ceres', 17: 'Pallas', 18: 'Juno', 19: 'Vesta', 20: 'Part of Fortune',
};

String watchBodyName(int id) => ParabolaBridge.isAvailable
    ? ParabolaBridge().bodyName(id)
    : (kWatchBodyFallbackNames[id] ?? 'Body$id');

String watchAspectLabel(double angle) {
  for (final (a, name) in kWatchAspects) {
    if ((a - angle).abs() < 0.01) return name;
  }
  final rounded = angle == angle.roundToDouble()
      ? angle.toStringAsFixed(0)
      : angle.toStringAsFixed(1);
  return '$rounded° aspect';
}

/// Build the wire payload for a Sky-only Pattern Watch: any transiting body
/// forming an aspect to another sky body or to a fixed zodiac degree.
///
/// Pass [targetBody] for a body-to-body aspect, or [signIndex] +
/// [degreeInSign] for a fixed degree. No saved chart is required.
Map<String, dynamic> buildTransitWatchDraft({
  required int bodyA,
  required double angleDeg,
  required double orbDeg,
  required double lookaheadDays,
  required bool enabled,
  int? targetBody,
  int? signIndex,
  double? degreeInSign,
  String? title,
}) {
  final Map<String, dynamic> target;
  final String targetName;
  if (targetBody != null) {
    target = {'kind': 'skyBody', 'bodyB': targetBody};
    targetName = watchBodyName(targetBody);
  } else {
    final sign = signIndex ?? 0;
    final degree = degreeInSign ?? 0.0;
    final lon = sign * 30.0 + degree;
    final label = '${degree.toStringAsFixed(1)}° ${kWatchSignNames[sign]}';
    target = {
      'kind': 'fixedLongitude',
      'lonDeg': lon,
      'label': label,
    };
    targetName = label;
  }

  final typed = (title ?? '').trim();
  final resolvedTitle = typed.isEmpty
      ? '${watchBodyName(bodyA)} ${watchAspectLabel(angleDeg)} $targetName'
      : typed;

  return {
    'id': '',
    'title': resolvedTitle,
    'enabled': enabled,
    'lookaheadDays': lookaheadDays,
    'query': {
      'clauses': [
        {
          'bodyA': bodyA,
          'target': target,
          'angleDeg': angleDeg,
          'orbDeg': orbDeg,
        },
      ],
      'matchMode': 'all',
      'moonPhases': <String>[],
      'separateByMoonPhase': false,
      'eclipseOnly': false,
      'scanDirection': {'kind': 'nearestToCurrent'},
      'maxResults': 64,
    },
    'knowledgeSlugs': <String>[],
    'createdUtc': DateTime.now().toUtc().toIso8601String(),
  };
}

/// Proactive Notification Bus Center & Alert Subscription Manager.
///
/// Displays active personal guidance and opt-in client check-in alerts,
/// lets the investigator configure alert categories/lead days/quiet hours
/// (and opt out of investigator self-alerts if desired), and toggles per-chart
/// opt-in subscriptions.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  NotificationBusSnapshot? _snapshot;
  NotificationPreferences? _editingPrefs;
  List<Map<String, dynamic>> _patternWatches = const [];
  bool _loading = true;
  bool _savingPrefs = false;
  String? _error;
  AppLocalizations get _l => l10nOf(context);

  Map<int, String> get _lotLabels => {
        0: _l.setNotifLotFortune,
        1: _l.setNotifLotSpirit,
        2: _l.setNotifLotEros,
        3: _l.setNotifLotNecessity,
        4: _l.setNotifLotCourage,
        5: _l.setNotifLotVictory,
        6: _l.setNotifLotNemesis,
      };

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    NotificationBusService.instance.addListener(_onServiceChanged);
    _loadData();
  }

  @override
  void dispose() {
    NotificationBusService.instance.removeListener(_onServiceChanged);
    _tabCtrl.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    final snap = NotificationBusService.instance.snapshot;
    if (snap != null) {
      setState(() {
        _snapshot = snap;
        _editingPrefs ??= snap.preferences;
        _loading = false;
      });
    }
  }

  Future<void> _loadData({bool forceEvaluate = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      NotificationBusSnapshot? snap;
      if (forceEvaluate) {
        snap = await NotificationBusService.instance.evaluateNow(
          dispatchOsAlerts: false,
        );
      } else {
        snap =
            NotificationBusService.instance.snapshot ??
            await NotificationBusService.instance.evaluateNow(
              dispatchOsAlerts: false,
            );
      }
      if (!mounted) return;
      final prefs =
          snap?.preferences ??
          (ParabolaBridge.isAvailable
              ? ParabolaBridge().getNotificationPreferences()
              : const NotificationPreferences());
      final watches = ParabolaBridge.isAvailable
          ? ParabolaBridge().listPatternWatches()
          : const <Map<String, dynamic>>[];
      setState(() {
        _snapshot = snap;
        _editingPrefs = prefs;
        _patternWatches = watches;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Bad state: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _savePreferences(NotificationPreferences next) async {
    setState(() {
      _editingPrefs = next;
      _savingPrefs = true;
    });
    try {
      await NotificationBusService.instance.updatePreferences(next);
      if (mounted) {
        setState(() {
          _snapshot = NotificationBusService.instance.snapshot;
          _editingPrefs = _snapshot?.preferences ?? next;
          _savingPrefs = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _savingPrefs = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l.setNotifUpdateFailed('$e'))),
        );
      }
    }
  }

  Future<void> _openAlertTarget(AstroAlertItem item) async {
    if (item.caseId.isEmpty) {
      // Sky-only transit watches have no chart to open. Jump the sky timeline
      // to the exact event so the person can see the aspect in context.
      final loc = AppThemeController.instance.userLocation;
      await Navigator.pushNamed(
        context,
        '/timeline',
        arguments: {
          'jdUt': item.eventJd > 0 ? item.eventJd : nowUtcJd(),
          'lat': loc?.lat ?? 51.4779,
          'lon': loc?.lon ?? -0.0015,
          'locationName': loc?.locationName ?? 'Greenwich Observatory',
          'title': item.title,
        },
      );
      await _loadData(forceEvaluate: true);
      return;
    }
    if (!ParabolaBridge.isAvailable) return;
    final caseData = ParabolaBridge().getCase(item.caseId);
    if (!mounted) return;
    if (caseData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_l.setNotifCaseLoadFailed),
        ),
      );
      return;
    }
    await Navigator.pushNamed(
      context,
      '/case_workspace',
      arguments: {
        'caseId': item.caseId,
        'caseData': caseData,
        'initialChartId': item.chartId,
        // Same as the OS notification: that person's transits at the event.
        'openChartId': item.chartId,
        if (item.eventJd > 0) 'transitFocusJd': item.eventJd,
      },
    );
    await _loadData(forceEvaluate: true);
  }

  @override
  Widget build(BuildContext context) {
    final activeCount =
        _snapshot?.alerts.where((a) => !a.dismissed).length ?? 0;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(_l.setNotifTitle),
        backgroundColor: AppTheme.appBarSurface,
        actions: [
          const LanguageQuickToggleButton(),
          if (_savingPrefs)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            key: const Key('notifications_refresh_btn'),
            tooltip: _l.setNotifEvaluateTooltip,
            icon: const Icon(PIcons.refresh_rounded),
            onPressed: () => _loadData(forceEvaluate: true),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: AppTheme.primary,
          labelColor: AppTheme.text,
          unselectedLabelColor: AppTheme.textMuted,
          tabs: [
            Tab(text: _l.setNotifTabAlerts(activeCount)),
            Tab(text: _l.setNotifTabSettings),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : _error != null
          ? _buildErrorState()
          : Column(
              children: [
                if (NotificationBusService.instance.osNotificationsBlocked)
                  _buildBlockedBanner(),
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildAlertsFeedTab(),
                      _buildSettingsAndChartsTab(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  /// Shown when the OS is blocking PARABOLA's notifications, so alerts are
  /// held back. Asks again, or opens system settings once Android stops
  /// showing the permission dialog.
  Widget _buildBlockedBanner() {
    return Material(
      key: const Key('notifications_blocked_banner'),
      color: AppTheme.error.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Icon(PIcons.notifications_off_outlined, color: AppTheme.error),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _l.setNotifBlocked,
                style: TextStyle(color: AppTheme.text, fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: _allowNotifications,
              child: Text(_l.setNotifAllow),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _allowNotifications() async {
    final platform = ParabolaPlatformService.instance;
    final granted = await platform.ensureNotificationPermission();
    if (!granted) {
      await platform.openNotificationSettings();
      return;
    }
    await NotificationBusService.instance.evaluateNow();
    if (mounted) setState(() {});
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PIcons.notifications_off_outlined,
              size: 42,
              color: AppTheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              _error ?? _l.setNotifLoadFailed,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.text),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadData(forceEvaluate: true),
              icon: const Icon(PIcons.refresh_rounded),
              label: Text(_l.actionRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertsFeedTab() {
    final snap = _snapshot;
    final visibleAlerts = (snap?.alerts ?? const <AstroAlertItem>[])
        .where((a) => !a.dismissed)
        .toList();

    if (visibleAlerts.isEmpty) {
      return Center(
        // Scrolls when large text makes the message taller than the tab.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                PIcons.notifications_none_rounded,
                size: 48,
                color: AppTheme.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                _l.setNotifEmptyTitle,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _l.setNotifEmptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: visibleAlerts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = visibleAlerts[index];
        return _buildAlertCard(item);
      },
    );
  }

  Widget _buildAlertCard(AstroAlertItem item) {
    final isClient = item.isClientAlert;
    final badgeColor = isClient ? AppTheme.gold : AppTheme.primary;
    final severityColor = item.severity == 'major'
        ? AppTheme.warning
        : item.severity == 'notable'
        ? AppTheme.secondary
        : AppTheme.textMuted;

    final timingChip = item.daysUntil == 0
        ? _l.setNotifToday
        : item.daysUntil > 0
        ? _l.setNotifInDays(item.daysUntil)
        : _l.setNotifDaysAgo(item.daysUntil.abs());

    return InkWell(
      key: Key('alert_card_${item.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openAlertTarget(item),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isClient
                ? AppTheme.gold.withValues(alpha: 0.45)
                : AppTheme.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Wraps instead of overflowing on narrow screens / big text.
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _pillBadge(
                        label: isClient ? _l.setNotifBadgeClient : _l.setNotifBadgePersonal,
                        color: badgeColor,
                        hPad: 8,
                        vPad: 3,
                        bordered: true,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                      _pillBadge(
                        label: timingChip,
                        color: severityColor,
                        bgAlpha: 0.14,
                        vPad: 3,
                      ),
                      if (item.category == 'dasha_shift')
                        _pillBadge(
                          badgeKey: Key('alert_dasha_badge_${item.id}'),
                          label: _l.setNotifBadgeDasha,
                          color: AppTheme.gold,
                          vPad: 3,
                          bordered: true,
                          borderAlpha: 0.45,
                          fontWeight: FontWeight.w800,
                          icon: PIcons.auto_graph_rounded,
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: _l.setNotifAlertActions,
                  icon: Icon(PIcons.more_horiz, color: AppTheme.textMuted),
                  onSelected: (value) async {
                    if (value == 'dismiss') {
                      await NotificationBusService.instance.dismiss(item.id);
                    } else if (value == 'snooze_24') {
                      await NotificationBusService.instance.snooze(
                        item.id,
                        hours: 24,
                      );
                    } else if (value == 'snooze_72') {
                      await NotificationBusService.instance.snooze(
                        item.id,
                        hours: 72,
                      );
                    } else if (value == 'snooze_168') {
                      await NotificationBusService.instance.snooze(
                        item.id,
                        hours: 168,
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'snooze_24',
                      child: Text(_l.setNotifSnooze24h),
                    ),
                    PopupMenuItem(
                      value: 'snooze_72',
                      child: Text(_l.setNotifSnooze3d),
                    ),
                    PopupMenuItem(
                      value: 'snooze_168',
                      child: Text(_l.setNotifSnooze7d),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'dismiss',
                      child: Text(_l.setNotifDismissAlert),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.body,
              style: TextStyle(
                color: AppTheme.text.withValues(alpha: 0.9),
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  PIcons.person_outline,
                  size: 14,
                  color: AppTheme.textMuted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    [
                      item.chartLabel,
                      if (item.signName != null) item.signName!,
                      if (item.houseNumber != null) _l.setNotifHouse(item.houseNumber!),
                    ].join(' • '),
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      NotificationBusService.instance.dismiss(item.id),
                  icon: const Icon(PIcons.check_rounded, size: 16),
                  label: Text(_l.setNotifDismiss),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textMuted,
                    visualDensity: AppDensity.compact,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsAndChartsTab() {
    final prefs = _editingPrefs ?? const NotificationPreferences();
    final monitored =
        _snapshot?.monitoredCharts ?? const <MonitoredChartSummary>[];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: _l.setNotifBehavior,
          children: [
            SwitchListTile.adaptive(
              key: const Key('notify_master_enabled_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                _l.setNotifEnable,
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                _l.setNotifEnableSubtitle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              value: prefs.enabled,
              onChanged: (v) => _savePreferences(prefs.copyWith(enabled: v)),
            ),
            const Divider(height: 16),
            SwitchListTile.adaptive(
              key: const Key('notify_investigator_auto_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                _l.setNotifInvestigatorAuto,
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                _l.setNotifInvestigatorAutoSubtitle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              value: prefs.investigatorAlertsEnabled,
              onChanged: (v) => _savePreferences(
                prefs.copyWith(investigatorAlertsEnabled: v),
              ),
            ),
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: _dropdownSetting<int>(
                    label: _l.setNotifAdvanceLead,
                    value: prefs.defaultLeadDays,
                    options: const [0, 1, 2, 3, 5, 7, 14, 30],
                    format: (d) => d == 0 ? _l.setNotifSameDay : _l.setNotifDaysBefore(d),
                    onChanged: (d) =>
                        _savePreferences(prefs.copyWith(defaultLeadDays: d)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdownSetting<int>(
                    label: _l.setNotifScanHorizon,
                    value: prefs.horizonDays,
                    options: const [7, 14, 21, 30, 45, 60, 90],
                    format: (d) => _l.setNotifNextDays(d),
                    onChanged: (d) =>
                        _savePreferences(prefs.copyWith(horizonDays: d)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _dropdownSetting<int>(
                    label: _l.setNotifCheckCadence,
                    value: prefs.checkIntervalMinutes,
                    options: const [15, 30, 60, 120, 360, 720, 1440],
                    format: (m) =>
                        m >= 60 ? _l.setNotifEveryHours(m ~/ 60) : _l.setNotifEveryMinutes(m),
                    onChanged: (m) => _savePreferences(
                      prefs.copyWith(checkIntervalMinutes: m),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      _l.setNotifQuietHours('${prefs.quietStartHour}', '${prefs.quietEndHour}'),
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                    ),
                    value: prefs.quietHoursEnabled,
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(quietHoursEnabled: v)),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _sectionCard(
          title: _l.setNotifExtraPoints,
          children: [
            Text(
              _l.setNotifExtraPointsBody,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in prefs.midpointTargets)
                  InputChip(
                    key: Key('notify_midpoint_$id'),
                    label: Text(localizeAstroName(_l, watchBodyName(id))),
                    onDeleted: () => _savePreferences(prefs.copyWith(
                      midpointTargets: [
                        ...prefs.midpointTargets.where((x) => x != id),
                      ],
                    )),
                  ),
                ActionChip(
                  key: const Key('notify_add_midpoint'),
                  avatar: const Icon(PIcons.add, size: 16),
                  label: Text(_l.setNotifWatchMidpoint),
                  onPressed: () async {
                    final id = await showMidpointPicker(
                      context,
                      exclude: prefs.midpointTargets.toSet(),
                    );
                    if (id == null) return;
                    _savePreferences(prefs.copyWith(
                      midpointTargets: [...prefs.midpointTargets, id],
                    ));
                  },
                ),
                ActionChip(
                  key: const Key('notify_choose_points'),
                  avatar: const Icon(PIcons.adjust_rounded, size: 16),
                  label: Text(_l.setNotifChoosePoints),
                  onPressed: () async {
                    final picked = await showBodySelectionSheet(
                      context,
                      title: _l.setNotifExtraPointsSheet,
                      initial: prefs.midpointTargets,
                      allowEmpty: true,
                    );
                    if (picked == null) return;
                    _savePreferences(
                        prefs.copyWith(midpointTargets: picked.toList()));
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildTransitWatchesSection(),
        const SizedBox(height: 16),
        _sectionCard(
          title: _l.setNotifCategories,
          children: () {
            final cats = prefs.categories;
            final categoryDefs = [
              (
                'notify_cat_lunations',
                _l.setNotifCatLunations,
                cats.lunations,
                (bool v) => cats.copyWith(lunations: v),
              ),
              (
                'notify_cat_eclipses',
                _l.setNotifCatEclipses,
                cats.eclipses,
                (bool v) => cats.copyWith(eclipses: v),
              ),
              (
                'notify_cat_returns',
                _l.setNotifCatReturns,
                cats.lifecycleReturns,
                (bool v) => cats.copyWith(lifecycleReturns: v),
              ),
              (
                'notify_cat_transits',
                _l.setNotifCatTransits,
                cats.majorTransits,
                (bool v) => cats.copyWith(majorTransits: v),
              ),
              (
                'notify_cat_zr',
                _l.setNotifCatZr,
                cats.zrShifts,
                (bool v) => cats.copyWith(zrShifts: v),
              ),
              (
                'notify_cat_stations',
                _l.setNotifCatStations,
                cats.stations,
                (bool v) => cats.copyWith(stations: v),
              ),
              (
                'notify_cat_watches',
                _l.setNotifCatWatches,
                cats.customWatches,
                (bool v) => cats.copyWith(customWatches: v),
              ),
              (
                'notify_cat_dashas',
                _l.setNotifCatDashas,
                cats.dashaShifts,
                (bool v) => cats.copyWith(dashaShifts: v),
              ),
              (
                'notify_cat_elections',
                _l.setNotifCatElections,
                cats.elections,
                (bool v) => cats.copyWith(elections: v),
              ),
              (
                'notify_cat_almanac',
                _l.almNotifCategory,
                cats.almanac,
                (bool v) => cats.copyWith(almanac: v),
              ),
              (
                'notify_cat_varga',
                _l.setNotifCatVarga,
                cats.vargaIngresses,
                (bool v) => cats.copyWith(vargaIngresses: v),
              ),
            ];
            return [
              for (final (keyName, title, value, updateCat)
                  in categoryDefs) ...[
                _catSwitch(
                  key: Key(keyName),
                  title: title,
                  value: value,
                  onChanged: (v) => _savePreferences(
                    prefs.copyWith(categories: updateCat(v)),
                  ),
                ),
                if (keyName == 'notify_cat_zr' && cats.zrShifts) ...[
                  const SizedBox(height: 10),
                  Text(
                    _l.setNotifZrLots,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _lotLabels.entries.map((e) {
                      return FilterChip(
                        label: Text(e.value),
                        selected: prefs.zrLots.contains(e.key),
                        onSelected: (on) {
                          final nextLots = List<int>.from(prefs.zrLots);
                          if (on) {
                            if (!nextLots.contains(e.key)) nextLots.add(e.key);
                          } else if (nextLots.length > 1) {
                            nextLots.remove(e.key);
                          }
                          nextLots.sort();
                          _savePreferences(prefs.copyWith(zrLots: nextLots));
                        },
                      );
                    }).toList(),
                  ),
                ],
                if (keyName == 'notify_cat_almanac' && cats.almanac) ...[
                  const SizedBox(height: 10),
                  Text(
                    _l.almNotifJobsHint,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final job in kAlmanacJobs)
                        FilterChip(
                          key: Key('notify_almanac_$job'),
                          label: Text(_l.almJob(job)),
                          selected: prefs.almanacJobs.contains(job),
                          onSelected: (on) => _savePreferences(prefs.copyWith(
                            almanacJobs: [
                              for (final j in kAlmanacJobs)
                                if (j == job ? on : prefs.almanacJobs.contains(j)) j,
                            ],
                          )),
                        ),
                    ],
                  ),
                ],
                if (keyName == 'notify_cat_dashas' && cats.dashaShifts) ...[
                  const SizedBox(height: 6),
                  _dropdownSetting<String>(
                    label: _l.setNotifDashaSystem,
                    value: prefs.dashaSystem,
                    options: const ['vimshottari', 'yogini', 'both'],
                    format: (s) => switch (s) {
                      'yogini' => _l.setNotifDashaYogini,
                      'both' => _l.setNotifDashaBoth,
                      _ => _l.setNotifDashaVimshottari,
                    },
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(dashaSystem: v)),
                  ),
                  const SizedBox(height: 8),
                  _dropdownSetting<int>(
                    label: _l.setNotifDashaDepth,
                    value: prefs.dashaMinLevel,
                    options: const [1, 2, 3],
                    format: (lvl) => switch (lvl) {
                      1 => _l.setNotifDashaL1,
                      2 => _l.setNotifDashaL2,
                      _ => _l.setNotifDashaL3,
                    },
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(dashaMinLevel: v)),
                  ),
                  const SizedBox(height: 8),
                  _dropdownSetting<String>(
                    label: _l.setNotifDashaYearBasis,
                    value: prefs.dashaYearBasis,
                    options: const [
                      'tropical_365_2422',
                      'julian_365_25',
                      'sidereal_365_2564',
                      'savana_360',
                    ],
                    format: (b) => switch (b) {
                      'julian_365_25' => _l.setNotifYearJulian,
                      'sidereal_365_2564' => _l.setNotifYearSidereal,
                      'savana_360' => _l.setNotifYearSavana,
                      _ => _l.setNotifYearSolar,
                    },
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(dashaYearBasis: v)),
                  ),
                ],
              ],
            ];
          }(),
        ),
        const SizedBox(height: 16),
        _sectionCard(
          title: _l.stargazeCatHeader,
          children: [
            Text(
              _l.stargazeCatHint,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            for (final (keyName, title, value, update) in [
              ('notify_cat_parades', _l.stargazeCatParades, prefs.categories.planetParades,
                  (bool v) => prefs.categories.copyWith(planetParades: v)),
              ('notify_cat_meteors', _l.stargazeCatMeteors, prefs.categories.meteorShowers,
                  (bool v) => prefs.categories.copyWith(meteorShowers: v)),
              ('notify_cat_milky_way', _l.stargazeCatMilkyWay, prefs.categories.milkyWay,
                  (bool v) => prefs.categories.copyWith(milkyWay: v)),
              ('notify_cat_dark_weekends', _l.stargazeCatDarkWeekends, prefs.categories.darkWeekends,
                  (bool v) => prefs.categories.copyWith(darkWeekends: v)),
              ('notify_cat_local_eclipses', _l.stargazeCatEclipses, prefs.categories.localEclipses,
                  (bool v) => prefs.categories.copyWith(localEclipses: v)),
            ])
              _catSwitch(
                key: Key(keyName),
                title: title,
                value: value,
                onChanged: (v) => _savePreferences(prefs.copyWith(categories: update(v))),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _sectionCard(
          title: _l.setNotifSubscriptions,
          children: [
            if (monitored.isEmpty)
              Text(
                _l.setNotifNoCharts,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in {
                    for (final m in monitored) m.caseId: m.caseTitle,
                  }.entries)
                    ActionChip(
                      key: Key('notify_case_people_${c.key}'),
                      avatar: Icon(
                        PIcons.people_outline_rounded,
                        size: 16,
                        color: AppTheme.secondary,
                      ),
                      label: Text(_l.setNotifPeopleIn(c.value)),
                      onPressed: () => showCaseAlertsSheet(
                        context,
                        caseId: c.key,
                        caseTitle: c.value,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ...monitored.map((m) {
                final badge = m.subjectDesignation.toUpperCase();
                final isClient = m.subjectDesignation == 'client';
                final roleColor = isClient
                    ? AppTheme.gold
                    : m.isInvestigator
                    ? AppTheme.primary
                    : AppTheme.secondary;
                return SwitchListTile.adaptive(
                  key: Key('chart_alert_sub_${m.caseId}_${m.chartId}'),
                  contentPadding: EdgeInsets.zero,
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${m.chartLabel} (${m.caseTitle})',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _pillBadge(
                        label: m.isInvestigator ? _l.setNotifBadgeSelf : badge,
                        color: roleColor,
                        vPad: 2,
                        fontWeight: FontWeight.w700,
                      ),
                    ],
                  ),
                  subtitle: Text(
                    m.isLocked
                        ? _l.setNotifChartLocked
                        : isClient
                        ? _l.setNotifClientPrompt(m.chartLabel)
                        : m.isInvestigator
                        ? _l.setNotifAutoPersonal
                        : _l.setNotifOptInPersonal,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                  ),
                  value: m.alertsEnabled,
                  secondary: IconButton(
                    key: Key('chart_alert_types_${m.caseId}_${m.chartId}'),
                    tooltip: _l.setNotifAlertTypesFor(m.chartLabel),
                    icon: Icon(PIcons.tune_rounded, color: AppTheme.secondary),
                    onPressed: () => showPersonAlertTypesSheet(
                      context,
                      caseId: m.caseId,
                      chartId: m.chartId,
                      personLabel: m.chartLabel,
                    ),
                  ),
                  onChanged: m.isLocked
                      ? null
                      : (v) async {
                          await NotificationBusService.instance
                              .setChartSubscription(
                                caseId: m.caseId,
                                chartId: m.chartId,
                                enabled: v,
                              );
                        },
                );
              }),
            ],
          ],
        ),
      ],
    );
  }

  // ── Transit watches (any upcoming aspect, chart optional) ──────────────────

  Widget _buildTransitWatchesSection() {
    return _sectionCard(
      title: _l.setNotifWatchesTitle,
      children: [
        Text(
          _l.setNotifWatchesBody,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        if (_patternWatches.isEmpty)
          Text(
            _l.setNotifNoWatches,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
          )
        else
          for (final w in _patternWatches) _buildWatchRow(w),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('notify_add_transit_watch'),
            onPressed: _showTransitWatchDialog,
            icon: const Icon(PIcons.add, size: 18),
            label: Text(_l.setNotifNewTransitAlert),
          ),
        ),
      ],
    );
  }

  Widget _buildWatchRow(Map<String, dynamic> w) {
    final title = (w['title'] as String?) ?? 'Transit watch';
    final enabled = w['enabled'] != false;
    final chartLinked = (w['caseId'] as String?)?.isNotEmpty == true;
    final id = (w['id'] as String?) ?? '';
    final lookahead = (w['lookaheadDays'] as num?)?.toDouble() ?? 365.0;
    return Padding(
      key: Key('watch_row_$id'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (chartLinked) ...[
                      const SizedBox(width: 6),
                      _pillBadge(label: _l.setNotifChartBadge, color: AppTheme.gold),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _watchSummary(w),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                Text(
                  _l.setNotifLookaheadDays(lookahead.round()),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            key: Key('watch_enabled_$id'),
            value: enabled,
            onChanged: (v) => _setWatchEnabled(w, v),
          ),
          IconButton(
            key: Key('watch_delete_$id'),
            tooltip: _l.setNotifDeleteWatch,
            icon: Icon(PIcons.delete_outline, color: AppTheme.error, size: 20),
            onPressed: () => _deleteWatch(w),
          ),
        ],
      ),
    );
  }

  String _watchSummary(Map<String, dynamic> w) {
    final q = (w['query'] as Map?)?.cast<String, dynamic>() ?? const {};
    final clauses = (q['clauses'] as List?) ?? const [];
    if (clauses.isEmpty) return _l.setNotifNoClauses;
    final c = (clauses.first as Map).cast<String, dynamic>();
    final bodyA = (c['bodyA'] as num?)?.toInt();
    final target = (c['target'] as Map?)?.cast<String, dynamic>() ?? const {};
    final angle = (c['angleDeg'] as num?)?.toDouble() ?? 0.0;
    final orb = (c['orbDeg'] as num?)?.toDouble() ?? 3.0;
    final aName = bodyA == null ? _l.setNotifBody : localizeAstroName(_l, watchBodyName(bodyA));
    final tName = (target['kind'] as String?) == 'fixedLongitude'
        ? (target['label'] as String?) ?? _l.setNotifFixedDegree
        : localizeAstroName(_l, watchBodyName((target['bodyB'] as num?)?.toInt() ?? 0));
    final extra = clauses.length > 1 ? _l.setNotifMoreClauses(clauses.length - 1) : '';
    return _l.setNotifWatchSummary(aName, localizeAstroName(_l, watchAspectLabel(angle)), tName,
        formatDecimal(orb, 1), extra);
  }

  Future<void> _showTransitWatchDialog() async {
    if (!ParabolaBridge.isAvailable) return;
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _TransitWatchDialog(),
    );
    if (draft == null || !mounted) return;
    try {
      final watches = ParabolaBridge().savePatternWatch(draft);
      setState(() => _patternWatches = watches);
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _snapshot = NotificationBusService.instance.snapshot);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.setNotifTransitSaved)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.setNotifTransitSaveFailed('$e'))),
      );
    }
  }

  Future<void> _setWatchEnabled(Map<String, dynamic> w, bool enabled) async {
    if (!ParabolaBridge.isAvailable) return;
    final next = Map<String, dynamic>.from(w)..['enabled'] = enabled;
    try {
      final watches = ParabolaBridge().savePatternWatch(next);
      if (mounted) setState(() => _patternWatches = watches);
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _snapshot = NotificationBusService.instance.snapshot);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.setNotifTransitUpdateFailed('$e'))),
      );
    }
  }

  Future<void> _deleteWatch(Map<String, dynamic> w) async {
    final id = (w['id'] as String?) ?? '';
    if (id.isEmpty || !ParabolaBridge.isAvailable) return;
    try {
      final watches = ParabolaBridge().deletePatternWatch(id);
      setState(() => _patternWatches = watches);
      showUndoToast(
        context,
        _l.shellRemovedNamed((w['title'] as String?) ?? _watchSummary(w)),
        () => _setWatchEnabled(w, w['enabled'] != false),
      );
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _snapshot = NotificationBusService.instance.snapshot);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.setNotifTransitDeleteFailed('$e'))),
      );
    }
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Material(
      color: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppTheme.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _pillBadge({
    Key? badgeKey,
    required String label,
    required Color color,
    double hPad = 7,
    double vPad = 2,
    double bgAlpha = 0.16,
    bool bordered = false,
    double borderAlpha = 0.5,
    FontWeight fontWeight = FontWeight.w600,
    double? letterSpacing,
    IconData? icon,
  }) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 10,
        fontWeight: fontWeight,
        letterSpacing: letterSpacing,
      ),
    );
    return Container(
      key: badgeKey,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: BoxDecoration(
        color: color.withValues(alpha: bgAlpha),
        borderRadius: BorderRadius.circular(999),
        border: bordered
            ? Border.all(color: color.withValues(alpha: borderAlpha))
            : null,
      ),
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 11, color: color),
                const SizedBox(width: 3),
                Flexible(child: text),
              ],
            ),
    );
  }

  Widget _catSwitch({
    Key? key,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title, style: TextStyle(color: AppTheme.text, fontSize: 13)),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _dropdownSetting<T>({
    required String label,
    required T value,
    required List<T> options,
    required String Function(T) format,
    required ValueChanged<T> onChanged,
  }) {
    final safeValue = options.contains(value) ? value : options.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<T>(
          value: safeValue,
          isExpanded: true,
          dropdownColor: AppTheme.surface,
          style: TextStyle(color: AppTheme.text, fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppTheme.surfaceHighlight,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
          ),
          items: options
              .map(
                (o) => DropdownMenuItem<T>(
                  value: o,
                  child: Text(format(o), overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

/// Configurator for an arbitrary upcoming transit: any transiting body,
/// aspect angle, and target (another sky body or a fixed zodiac degree).
/// It needs no chart, though a chart-linked watch can also be edited here.
class _TransitWatchDialog extends StatefulWidget {
  const _TransitWatchDialog();

  @override
  State<_TransitWatchDialog> createState() => _TransitWatchDialogState();
}

class _TransitWatchDialogState extends State<_TransitWatchDialog> {
  AppLocalizations get _l => l10nOf(context);
  final _titleCtrl = TextEditingController();
  final _angleCtrl = TextEditingController(text: '120');
  final _orbCtrl = TextEditingController(text: '3');
  final _degreeCtrl = TextEditingController(text: '0');

  int _bodyA = 5; // Jupiter
  int _bodyB = 6; // Saturn
  String _targetKind = 'skyBody'; // skyBody | fixedDegree
  int _signIndex = 0;
  double _lookaheadDays = 365.0;
  bool _enabled = true;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _angleCtrl.dispose();
    _orbCtrl.dispose();
    _degreeCtrl.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Widget _bodyDropdown(
    String label,
    int value,
    ValueChanged<int> onChanged,
  ) {
    final safe = kWatchBodyIds.contains(value) ? value : kWatchBodyIds.first;
    return DropdownButtonFormField<int>(
      value: safe,
      isExpanded: true,
      dropdownColor: AppTheme.surface,
      style: TextStyle(color: AppTheme.text, fontSize: 13),
      decoration: _fieldDecoration(label),
      items: [
        for (final id in kWatchBodyIds)
          DropdownMenuItem<int>(
            value: id,
            child: Text(
              localizeAstroName(_l, watchBodyName(id)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  InputDecoration _fieldDecoration(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: AppTheme.surfaceHighlight,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      );

  void _submit() {
    final angle = _parse(_angleCtrl);
    final orb = _parse(_orbCtrl);
    final degree = _parse(_degreeCtrl);
    if (angle == null || angle < 0 || angle > 360) {
      setState(() => _error = _l.setNotifErrAngle);
      return;
    }
    if (orb == null || orb <= 0 || orb > 30) {
      setState(() => _error = _l.setNotifErrOrb);
      return;
    }
    if (_targetKind == 'fixedDegree' &&
        (degree == null || degree < 0 || degree >= 30)) {
      setState(() => _error = _l.setNotifErrDegree);
      return;
    }

    Navigator.pop(
      context,
      buildTransitWatchDraft(
        bodyA: _bodyA,
        angleDeg: angle,
        orbDeg: orb,
        lookaheadDays: _lookaheadDays,
        enabled: _enabled,
        title: _titleCtrl.text,
        targetBody: _targetKind == 'skyBody' ? _bodyB : null,
        signIndex: _targetKind == 'fixedDegree' ? _signIndex : null,
        degreeInSign: _targetKind == 'fixedDegree' ? degree : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(_l.setNotifDialogTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('watch_title_field'),
                controller: _titleCtrl,
                style: TextStyle(color: AppTheme.text),
                decoration: _fieldDecoration(_l.setNotifAlertName),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _bodyDropdown(
                      _l.setNotifTransitingBody,
                      _bodyA,
                      (v) => setState(() => _bodyA = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('watch_angle_field'),
                      controller: _angleCtrl,
                      keyboardType: TextInputType.number,
                      style: TextStyle(color: AppTheme.text),
                      decoration: _fieldDecoration(_l.setNotifAspectAngle),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final (a, name) in kWatchAspects)
                    ChoiceChip(
                      label: Text(
                        localizeAstroName(_l, name),
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: (_parse(_angleCtrl) ?? -1) == a,
                      onSelected: (_) => setState(() {
                        _angleCtrl.text = a.toStringAsFixed(0);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('watch_target_kind'),
                value: _targetKind,
                dropdownColor: AppTheme.surface,
                style: TextStyle(color: AppTheme.text, fontSize: 13),
                decoration: _fieldDecoration(_l.setNotifTarget),
                items: [
                  DropdownMenuItem(
                    value: 'skyBody',
                    child: Text(_l.setNotifTargetSky),
                  ),
                  DropdownMenuItem(
                    value: 'fixedDegree',
                    child: Text(_l.setNotifTargetFixed),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _targetKind = v);
                },
              ),
              const SizedBox(height: 8),
              if (_targetKind == 'skyBody')
                _bodyDropdown(
                  _l.setNotifTargetBody,
                  _bodyB,
                  (v) => setState(() => _bodyB = v),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: _signIndex,
                        isExpanded: true,
                        dropdownColor: AppTheme.surface,
                        style: TextStyle(color: AppTheme.text, fontSize: 13),
                        decoration: _fieldDecoration(_l.setNotifSign),
                        items: [
                          for (var i = 0; i < kWatchSignNames.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(localizeAstroName(_l, kWatchSignNames[i])),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _signIndex = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('watch_degree_field'),
                        controller: _degreeCtrl,
                        keyboardType: TextInputType.number,
                        style: TextStyle(color: AppTheme.text),
                        decoration: _fieldDecoration(_l.setNotifDegreeField),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('watch_orb_field'),
                      controller: _orbCtrl,
                      keyboardType: TextInputType.number,
                      style: TextStyle(color: AppTheme.text),
                      decoration: _fieldDecoration(_l.setNotifOrb),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<double>(
                      value: _lookaheadDays,
                      dropdownColor: AppTheme.surface,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: _fieldDecoration(_l.setNotifLookahead),
                      items: [
                        for (final d in const [30, 60, 90, 180])
                          DropdownMenuItem(value: d.toDouble(), child: Text(_l.setNotifDaysN(d))),
                        DropdownMenuItem(value: 365.0, child: Text(_l.setNotifOneYear)),
                        DropdownMenuItem(value: 730.0, child: Text(_l.setNotifTwoYears)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _lookaheadDays = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  _l.setNotifEnabled,
                  style: TextStyle(color: AppTheme.text, fontSize: 13),
                ),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  key: const Key('watch_dialog_error'),
                  style: TextStyle(color: AppTheme.error, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_l.actionCancel),
        ),
        ElevatedButton(
          key: const Key('watch_save_btn'),
          onPressed: _submit,
          child: Text(_l.setNotifSaveAlert),
        ),
      ],
    );
  }
}
