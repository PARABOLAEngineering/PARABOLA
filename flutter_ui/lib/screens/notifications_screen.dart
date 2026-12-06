import 'package:flutter/material.dart';

import '../widgets/case_alerts_sheet.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/body_categories.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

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

  static const Map<int, String> _lotLabels = {
    0: 'Fortune',
    1: 'Spirit',
    2: 'Eros',
    3: 'Necessity',
    4: 'Courage',
    5: 'Victory',
    6: 'Nemesis',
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
          SnackBar(content: Text('Could not update alert settings: $e')),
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
        const SnackBar(
          content: Text('Case could not be loaded (check lock status).'),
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
        title: const Text('Notification Bus & Client Alerts'),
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
            tooltip: 'Evaluate Transits & Alerts Now',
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
            Tab(text: 'Alerts ($activeCount)'),
            const Tab(text: 'Subscriptions & Settings'),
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
                'System notifications are off for PARABOLA. Alerts are kept here until you allow them.',
                style: TextStyle(color: AppTheme.text, fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: _allowNotifications,
              child: const Text('Allow'),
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
              _error ?? 'Failed loading notifications',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.text),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadData(forceEvaluate: true),
              icon: const Icon(PIcons.refresh_rounded),
              label: const Text('Retry'),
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
        child: Padding(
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
                'No upcoming alerts in the current window.',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Your own investigator chart is monitored automatically unless opted out. Other human & client charts appear here when opted in.',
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
        ? 'Today'
        : item.daysUntil > 0
        ? 'In ${item.daysUntil}d'
        : '${item.daysUntil.abs()}d ago';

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
                        label: isClient ? 'CLIENT CHECK-IN' : 'PERSONAL',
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
                          label: 'DASHA',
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
                  tooltip: 'Alert actions',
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
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'snooze_24',
                      child: Text('Snooze 24 hours'),
                    ),
                    PopupMenuItem(
                      value: 'snooze_72',
                      child: Text('Snooze 3 days'),
                    ),
                    PopupMenuItem(
                      value: 'snooze_168',
                      child: Text('Snooze 7 days'),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'dismiss',
                      child: Text('Dismiss alert'),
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
                      if (item.houseNumber != null) 'House ${item.houseNumber}',
                    ].join(' • '),
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      NotificationBusService.instance.dismiss(item.id),
                  icon: const Icon(PIcons.check_rounded, size: 16),
                  label: const Text('Dismiss'),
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
          title: 'Notification Bus Behavior',
          children: [
            SwitchListTile.adaptive(
              key: const Key('notify_master_enabled_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Enable Proactive Notification Bus',
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Evaluate upcoming lunations, transits, lifecycle returns, and ZR shifts in the background.',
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
                'Auto-Alert on Investigator Chart',
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Your own chart receives advance alerts automatically unless you opt out here (or override per chart below).',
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
                    label: 'Advance Lead',
                    value: prefs.defaultLeadDays,
                    options: const [0, 1, 2, 3, 5, 7, 14, 30],
                    format: (d) => d == 0 ? 'Same day' : '$d days before',
                    onChanged: (d) =>
                        _savePreferences(prefs.copyWith(defaultLeadDays: d)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdownSetting<int>(
                    label: 'Scan Horizon',
                    value: prefs.horizonDays,
                    options: const [7, 14, 21, 30, 45, 60, 90],
                    format: (d) => 'Next $d days',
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
                    label: 'Check Cadence',
                    value: prefs.checkIntervalMinutes,
                    options: const [15, 30, 60, 120, 360, 720, 1440],
                    format: (m) =>
                        m >= 60 ? 'Every ${m ~/ 60}h' : 'Every ${m}m',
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
                      'Quiet Hours (${prefs.quietStartHour}:00–${prefs.quietEndHour}:00)',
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
          title: 'Extra Natal Points',
          children: [
            Text(
              'Outer-planet transit alerts watch natal Sun, Moon, Venus, '
              'Mars and the angles. Add any other points you want watched: '
              'planets, asteroids, lots or midpoints.',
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
                    label: Text(watchBodyName(id)),
                    onDeleted: () => _savePreferences(prefs.copyWith(
                      midpointTargets: [
                        ...prefs.midpointTargets.where((x) => x != id),
                      ],
                    )),
                  ),
                ActionChip(
                  key: const Key('notify_add_midpoint'),
                  avatar: const Icon(PIcons.add, size: 16),
                  label: const Text('Watch a midpoint'),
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
                  label: const Text('Choose points'),
                  onPressed: () async {
                    final picked = await showBodySelectionSheet(
                      context,
                      title: 'Extra natal points to watch',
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
          title: 'Alert Categories & Zodiacal Releasing Lots',
          children: () {
            final cats = prefs.categories;
            final categoryDefs = [
              (
                'notify_cat_lunations',
                'New & Full Moons (with natal house)',
                cats.lunations,
                (bool v) => cats.copyWith(lunations: v),
              ),
              (
                'notify_cat_eclipses',
                'Solar & Lunar Eclipses',
                cats.eclipses,
                (bool v) => cats.copyWith(eclipses: v),
              ),
              (
                'notify_cat_returns',
                'Lifecycle Returns (Saturn, Jupiter, Uranus Opposition, Chiron, Nodal)',
                cats.lifecycleReturns,
                (bool v) => cats.copyWith(lifecycleReturns: v),
              ),
              (
                'notify_cat_transits',
                'Major Outer-to-Inner Transits & Profection Time Lord Hits',
                cats.majorTransits,
                (bool v) => cats.copyWith(majorTransits: v),
              ),
              (
                'notify_cat_zr',
                'Major Zodiacal Releasing L1 / L2 Chapter Shifts',
                cats.zrShifts,
                (bool v) => cats.copyWith(zrShifts: v),
              ),
              (
                'notify_cat_stations',
                'Planetary Retrograde & Direct Stations',
                cats.stations,
                (bool v) => cats.copyWith(stations: v),
              ),
              (
                'notify_cat_watches',
                'Custom Celestial Pattern Watches',
                cats.customWatches,
                (bool v) => cats.copyWith(customWatches: v),
              ),
              (
                'notify_cat_dashas',
                'Vedic Dasha Transitions (MD / AD / PD)',
                cats.dashaShifts,
                (bool v) => cats.copyWith(dashaShifts: v),
              ),
              (
                'notify_cat_elections',
                'Custom Election Reminders (Electional Lab / CLI)',
                cats.elections,
                (bool v) => cats.copyWith(elections: v),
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
                    'Monitored ZR Lots:',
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
                if (keyName == 'notify_cat_dashas' && cats.dashaShifts) ...[
                  const SizedBox(height: 6),
                  _dropdownSetting<String>(
                    label: 'Dasha Alert System',
                    value: prefs.dashaSystem,
                    options: const ['vimshottari', 'yogini', 'both'],
                    format: (s) => switch (s) {
                      'yogini' => 'Yogini (36y)',
                      'both' => 'Both (Vimshottari + Yogini)',
                      _ => 'Vimshottari (120y)',
                    },
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(dashaSystem: v)),
                  ),
                  const SizedBox(height: 8),
                  _dropdownSetting<int>(
                    label: 'Dasha Alert Depth',
                    value: prefs.dashaMinLevel,
                    options: const [1, 2, 3],
                    format: (lvl) => switch (lvl) {
                      1 => 'Mahadasha Only (L1)',
                      2 => 'Mahadasha + Antardasha (L1–L2)',
                      _ => 'Down to Pratyantardasha (L1–L3)',
                    },
                    onChanged: (v) =>
                        _savePreferences(prefs.copyWith(dashaMinLevel: v)),
                  ),
                  const SizedBox(height: 8),
                  _dropdownSetting<String>(
                    label: 'Dasha Year Basis',
                    value: prefs.dashaYearBasis,
                    options: const [
                      'tropical_365_2422',
                      'julian_365_25',
                      'sidereal_365_2564',
                      'savana_360',
                    ],
                    format: (b) => switch (b) {
                      'julian_365_25' => '365.25d Julian',
                      'sidereal_365_2564' => '365.2564d Sidereal',
                      'savana_360' => '360d Savana',
                      _ => '365.2422d Solar (BPHS)',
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
          title: 'Chart Subscriptions (Client & Other Charts are Opt-In)',
          children: [
            if (monitored.isEmpty)
              Text(
                'No unlocked charts found in the Vault.',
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
                      label: Text('People in ${c.value}'),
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
                        label: m.isInvestigator ? 'SELF' : badge,
                        color: roleColor,
                        vPad: 2,
                        fontWeight: FontWeight.w700,
                      ),
                    ],
                  ),
                  subtitle: Text(
                    m.isLocked
                        ? 'Chart is locked — unlock to evaluate alerts.'
                        : isClient
                        ? 'Opt-in practitioner prompt (e.g. "${m.chartLabel}\'s Saturn Return is coming up; check in?")'
                        : m.isInvestigator
                        ? 'Automatic personal actionable alerts (unless opted out).'
                        : 'Opt-in personal chart tracking.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                  ),
                  value: m.alertsEnabled,
                  secondary: IconButton(
                    key: Key('chart_alert_types_${m.caseId}_${m.chartId}'),
                    tooltip: 'Alert types for ${m.chartLabel}',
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
      title: 'Transit Watches — Any Upcoming Aspect',
      children: [
        Text(
          'Watch any transit you want, with or without a saved chart. '
          'Sky-only watches compare two moving bodies, or a body crossing a '
          'fixed zodiac degree, so you can track Jupiter trine Saturn, Mars '
          'entering Aries, or anything else. Chart-linked watches are created '
          'from Pattern Search.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        if (_patternWatches.isEmpty)
          Text(
            'No transit watches yet.',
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
            label: const Text('New transit alert'),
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
                      _pillBadge(label: 'Chart', color: AppTheme.gold),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _watchSummary(w),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                Text(
                  'Lookahead ${lookahead.toStringAsFixed(0)} days',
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
            tooltip: 'Delete watch',
            icon: Icon(PIcons.delete_outline, color: AppTheme.error, size: 20),
            onPressed: () => _deleteWatch(id),
          ),
        ],
      ),
    );
  }

  String _watchSummary(Map<String, dynamic> w) {
    final q = (w['query'] as Map?)?.cast<String, dynamic>() ?? const {};
    final clauses = (q['clauses'] as List?) ?? const [];
    if (clauses.isEmpty) return 'No clauses';
    final c = (clauses.first as Map).cast<String, dynamic>();
    final bodyA = (c['bodyA'] as num?)?.toInt();
    final target = (c['target'] as Map?)?.cast<String, dynamic>() ?? const {};
    final angle = (c['angleDeg'] as num?)?.toDouble() ?? 0.0;
    final orb = (c['orbDeg'] as num?)?.toDouble() ?? 3.0;
    final aName = bodyA == null ? 'Body' : watchBodyName(bodyA);
    final tName = (target['kind'] as String?) == 'fixedLongitude'
        ? (target['label'] as String?) ?? 'fixed degree'
        : watchBodyName((target['bodyB'] as num?)?.toInt() ?? 0);
    final extra = clauses.length > 1 ? ' +${clauses.length - 1} more' : '';
    return '$aName ${watchAspectLabel(angle)} $tName'
        ' (orb ${orb.toStringAsFixed(1)}°)$extra';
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
        const SnackBar(content: Text('Transit alert saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save transit alert: $e')),
      );
    }
  }

  Future<void> _setWatchEnabled(Map<String, dynamic> w, bool enabled) async {
    if (!ParabolaBridge.isAvailable) return;
    final next = Map<String, dynamic>.from(w)..['enabled'] = enabled;
    try {
      final watches = ParabolaBridge().savePatternWatch(next);
      setState(() => _patternWatches = watches);
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _snapshot = NotificationBusService.instance.snapshot);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update transit alert: $e')),
      );
    }
  }

  Future<void> _deleteWatch(String id) async {
    if (id.isEmpty || !ParabolaBridge.isAvailable) return;
    try {
      final watches = ParabolaBridge().deletePatternWatch(id);
      setState(() => _patternWatches = watches);
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _snapshot = NotificationBusService.instance.snapshot);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete transit alert: $e')),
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
              watchBodyName(id),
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
      setState(() => _error = 'Enter an aspect angle between 0° and 360°.');
      return;
    }
    if (orb == null || orb <= 0 || orb > 30) {
      setState(() => _error = 'Enter an orb between 0° and 30°.');
      return;
    }
    if (_targetKind == 'fixedDegree' &&
        (degree == null || degree < 0 || degree >= 30)) {
      setState(() => _error = 'Enter a degree from 0 to 29.999°.');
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
      title: const Text('New Transit Alert'),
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
                decoration: _fieldDecoration('Alert name (optional)'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _bodyDropdown(
                      'Transiting body',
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
                      decoration: _fieldDecoration('Aspect angle (°)'),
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
                        name,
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
                decoration: _fieldDecoration('Target'),
                items: const [
                  DropdownMenuItem(
                    value: 'skyBody',
                    child: Text('Another sky body'),
                  ),
                  DropdownMenuItem(
                    value: 'fixedDegree',
                    child: Text('Fixed zodiac degree'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _targetKind = v);
                },
              ),
              const SizedBox(height: 8),
              if (_targetKind == 'skyBody')
                _bodyDropdown(
                  'Target body',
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
                        decoration: _fieldDecoration('Sign'),
                        items: [
                          for (var i = 0; i < kWatchSignNames.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(kWatchSignNames[i]),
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
                        decoration: _fieldDecoration('Degree 0–29.999'),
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
                      decoration: _fieldDecoration('Orb (°)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<double>(
                      value: _lookaheadDays,
                      dropdownColor: AppTheme.surface,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: _fieldDecoration('Lookahead'),
                      items: const [
                        DropdownMenuItem(value: 30.0, child: Text('30 days')),
                        DropdownMenuItem(value: 60.0, child: Text('60 days')),
                        DropdownMenuItem(value: 90.0, child: Text('90 days')),
                        DropdownMenuItem(value: 180.0, child: Text('180 days')),
                        DropdownMenuItem(value: 365.0, child: Text('1 year')),
                        DropdownMenuItem(value: 730.0, child: Text('2 years')),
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
                  'Enabled',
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
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('watch_save_btn'),
          onPressed: _submit,
          child: const Text('Save alert'),
        ),
      ],
    );
  }
}
