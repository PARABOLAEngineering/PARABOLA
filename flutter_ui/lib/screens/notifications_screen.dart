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
      setState(() {
        _snapshot = snap;
        _editingPrefs = prefs;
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
    if (item.caseId.isEmpty) return;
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
                    label: Text(ParabolaBridge().bodyName(id)),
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
