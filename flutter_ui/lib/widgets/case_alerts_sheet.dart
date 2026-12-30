import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../services/notification_bus_service.dart';
import '../theme.dart';

/// Alert types a person can get, in display order (ids match the Rust core).
const List<(String, String)> kAlertCategoryLabels = [
  ('major_transit', 'Major transits'),
  ('lifecycle_return', 'Returns & life cycles'),
  ('lunation', 'New & Full Moons'),
  ('eclipse', 'Eclipses'),
  ('station', 'Stations (retrograde / direct)'),
  ('zr_shift', 'Zodiacal Releasing shifts'),
  ('dasha_shift', 'Dasha shifts'),
  ('custom_watch', 'Custom watches'),
  ('varga_ingress', 'Varga ingresses (D9 / D10, modern)'),
];

bool _isPerson(MonitoredChartSummary m) =>
    m.subjectDesignation.toLowerCase() != 'event';

String _overrideKey(String caseId, String chartId) => '$caseId:$chartId';

List<String> _globalDefaults(NotificationPreferences p) => [
      if (p.categories.majorTransits) 'major_transit',
      if (p.categories.lifecycleReturns) 'lifecycle_return',
      if (p.categories.lunations) 'lunation',
      if (p.categories.eclipses) 'eclipse',
      if (p.categories.stations) 'station',
      if (p.categories.zrShifts) 'zr_shift',
      if (p.categories.dashaShifts) 'dasha_shift',
      if (p.categories.customWatches) 'custom_watch',
      if (p.categories.vargaIngresses) 'varga_ingress',
    ];

/// Checklist of the people in one case: subscribe all or some, and choose
/// alert types per person.
Future<void> showCaseAlertsSheet(
  BuildContext context, {
  required String caseId,
  String? caseTitle,
}) async {
  final bus = NotificationBusService.instance;
  if (bus.snapshot == null) await bus.evaluateNow(dispatchOsAlerts: false);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => _CaseAlertsSheet(caseId: caseId, caseTitle: caseTitle),
  );
}

/// The alert types for one person, with a "follow my defaults" switch.
Future<void> showPersonAlertTypesSheet(
  BuildContext context, {
  required String caseId,
  required String chartId,
  required String personLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => _PersonAlertTypes(
      caseId: caseId,
      chartId: chartId,
      personLabel: personLabel,
    ),
  );
}

class _CaseAlertsSheet extends StatelessWidget {
  final String caseId;
  final String? caseTitle;
  const _CaseAlertsSheet({required this.caseId, this.caseTitle});

  @override
  Widget build(BuildContext context) {
    final bus = NotificationBusService.instance;
    return ListenableBuilder(
      listenable: bus,
      builder: (context, _) {
        final people = [
          for (final m in bus.snapshot?.monitoredCharts ?? const <MonitoredChartSummary>[])
            if (m.caseId == caseId && _isPerson(m)) m,
        ];
        final unlocked = [for (final m in people) if (!m.isLocked) m];
        final onCount = unlocked.where((m) => m.alertsEnabled).length;
        final allValue = unlocked.isEmpty || onCount == 0
            ? false
            : onCount == unlocked.length
                ? true
                : null;
        return Padding(
          key: const Key('case_alerts_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                caseTitle == null ? 'Alerts for people in this case' : 'Alerts • $caseTitle',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'With alerts on for more than one person, notifications arrive as one digest.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              if (people.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('No people in this case yet.',
                      style: TextStyle(color: AppTheme.textMuted)),
                )
              else ...[
                CheckboxListTile.adaptive(
                  key: const Key('case_alerts_all'),
                  contentPadding: EdgeInsets.zero,
                  tristate: true,
                  value: allValue,
                  title: Text('Everyone in this case (${unlocked.length})',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  onChanged: unlocked.isEmpty
                      ? null
                      : (_) => bus.setChartSubscriptions(
                            caseId: caseId,
                            enabledByChartId: {
                              for (final m in unlocked) m.chartId: allValue != true,
                            },
                          ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in people)
                        CheckboxListTile.adaptive(
                          key: Key('case_alerts_person_${m.chartId}'),
                          contentPadding: EdgeInsets.zero,
                          value: m.alertsEnabled,
                          title: Text(m.chartLabel),
                          subtitle: Text(
                            m.isLocked
                                ? 'Locked: unlock to get alerts'
                                : _typesSummary(bus.snapshot!.preferences, m),
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                          ),
                          secondary: IconButton(
                            key: Key('case_alerts_types_${m.chartId}'),
                            tooltip: 'Alert types for ${m.chartLabel}',
                            icon: Icon(PIcons.tune_rounded, color: AppTheme.secondary),
                            onPressed: () => showPersonAlertTypesSheet(
                              context,
                              caseId: caseId,
                              chartId: m.chartId,
                              personLabel: m.chartLabel,
                            ),
                          ),
                          onChanged: m.isLocked
                              ? null
                              : (v) => bus.setChartSubscription(
                                    caseId: caseId,
                                    chartId: m.chartId,
                                    enabled: v ?? false,
                                  ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _typesSummary(NotificationPreferences prefs, MonitoredChartSummary m) {
  final custom = prefs.perChartOverrides[_overrideKey(m.caseId, m.chartId)]
      ?.categoriesOverride;
  if (custom == null) return 'Your default alert types';
  if (custom.isEmpty) return 'No alert types chosen';
  return 'Custom: ${custom.length} of ${kAlertCategoryLabels.length} types';
}

class _PersonAlertTypes extends StatelessWidget {
  final String caseId;
  final String chartId;
  final String personLabel;
  const _PersonAlertTypes({
    required this.caseId,
    required this.chartId,
    required this.personLabel,
  });

  @override
  Widget build(BuildContext context) {
    final bus = NotificationBusService.instance;
    return ListenableBuilder(
      listenable: bus,
      builder: (context, _) {
        final prefs = bus.snapshot?.preferences;
        if (prefs == null) return const SizedBox(height: 120);
        final custom =
            prefs.perChartOverrides[_overrideKey(caseId, chartId)]?.categoriesOverride;
        final effective = custom ?? _globalDefaults(prefs);
        return Padding(
          key: const Key('person_alert_types_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Alerts for $personLabel',
                  style: Theme.of(context).textTheme.titleMedium),
              SwitchListTile.adaptive(
                key: const Key('person_alert_types_follow_defaults'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Use my default alert types'),
                value: custom == null,
                onChanged: (follow) => bus.setChartCategories(
                  caseId: caseId,
                  chartId: chartId,
                  categories: follow ? null : List.of(effective),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final (id, label) in kAlertCategoryLabels)
                      CheckboxListTile.adaptive(
                        key: Key('person_alert_type_$id'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(label),
                        value: effective.contains(id),
                        // Ticking a box makes this person's list their own.
                        onChanged: (v) => bus.setChartCategories(
                          caseId: caseId,
                          chartId: chartId,
                          categories: [
                            for (final (cid, _) in kAlertCategoryLabels)
                              if (cid == id ? v == true : effective.contains(cid)) cid,
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
