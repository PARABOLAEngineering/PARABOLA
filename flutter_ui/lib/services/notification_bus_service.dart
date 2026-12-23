import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';
import 'alert_text.dart';
import 'notification_digest.dart';
import 'platform_service.dart';

/// Cross-platform proactive astrology notification scheduler and state bus.
///
/// Automatically evaluates the investigator's own chart(s) unless opted out,
/// and evaluates other charts (friends/family or `"client"` charts) only when
/// explicitly opted in. Coordinates immediate OS alerts for due items and
/// schedules upcoming notifications within the user's configured lead window.
class NotificationBusService extends ChangeNotifier {
  NotificationBusService._internal();

  static final NotificationBusService instance =
      NotificationBusService._internal();

  Timer? _timer;
  bool _started = false;
  bool _evaluating = false;
  bool _pendingReeval = false;
  bool _pendingDispatchOs = false;
  NotificationBusSnapshot? _snapshot;
  DateTime? _lastEvaluatedUtc;
  String? _lastError;
  bool _osNotificationsBlocked = false;

  NotificationBusSnapshot? get snapshot => _snapshot;
  bool get evaluating => _evaluating;
  DateTime? get lastEvaluatedUtc => _lastEvaluatedUtc;
  String? get lastError => _lastError;
  bool get isStarted => _started;

  /// True when the last sync found OS notifications blocked (permission
  /// denied or turned off in system settings). Alerts stay pending meanwhile.
  bool get osNotificationsBlocked => _osNotificationsBlocked;

  int get activeAlertCount =>
      _snapshot?.alerts.where((a) => !a.dismissed).length ?? 0;

  int get dueNowCount =>
      _snapshot?.dueNow.where((a) => !a.dismissed).length ?? 0;

  void start() {
    if (_started) return;
    _started = true;
    final inTest = Platform.environment['FLUTTER_TEST'] == 'true';
    if (!inTest) {
      unawaited(evaluateNow());
      _schedulePeriodicTimer();
    }
  }

  void stop() {
    _started = false;
    _pendingReeval = false;
    _pendingDispatchOs = false;
    _timer?.cancel();
    _timer = null;
  }

  void clearCachedState() {
    _snapshot = null;
    _lastEvaluatedUtc = null;
    _lastError = null;
    _pendingReeval = false;
    _pendingDispatchOs = false;
    notifyListeners();
  }

  void _schedulePeriodicTimer() {
    _timer?.cancel();
    if (!_started || Platform.environment['FLUTTER_TEST'] == 'true') return;
    final intervalMinutes =
        (_snapshot?.preferences.checkIntervalMinutes ?? 60).clamp(5, 1440);
    _timer = Timer.periodic(Duration(minutes: intervalMinutes), (_) {
      unawaited(evaluateNow());
    });
  }

  Future<NotificationBusSnapshot?> evaluateNow({
    double? referenceJdUt,
    bool dispatchOsAlerts = true,
  }) async {
    if (_evaluating) {
      _pendingReeval = true;
      _pendingDispatchOs = _pendingDispatchOs || dispatchOsAlerts;
      return _snapshot;
    }
    if (!ParabolaBridge.isAvailable) return null;

    _evaluating = true;
    _lastError = null;
    // Screens call this from initState: let the build finish before notifying.
    await null;
    notifyListeners();

    try {
      final sec = ParabolaBridge().getVaultSecurityStatus();
      if (sec.vaultEncrypted && !sec.unlocked) {
        return null;
      }

      // In the app language from here on: the screen, digests and OS notifications.
      final snap = localizeSnapshot(
        appL10n(),
        ParabolaBridge().evaluateNotificationBus(referenceJdUt: referenceJdUt),
      );
      _snapshot = snap;
      _lastEvaluatedUtc = DateTime.now().toUtc();

      if (dispatchOsAlerts && snap.preferences.enabled) {
        await _syncOsNotifications(snap);
      }

      _schedulePeriodicTimer();
      return snap;
    } catch (e) {
      _lastError = e.toString();
      return null;
    } finally {
      _evaluating = false;
      notifyListeners();
      if (_pendingReeval) {
        final pendingDispatch = _pendingDispatchOs;
        _pendingReeval = false;
        _pendingDispatchOs = false;
        unawaited(evaluateNow(dispatchOsAlerts: pendingDispatch));
      }
    }
  }

  /// Stable 31-bit notification id for an alert id. `String.hashCode` is not
  /// guaranteed stable across app runs, and the OS keys scheduled alarms by
  /// this number, so re-scheduling and cancelling need the same value forever.
  @visibleForTesting
  static int osNotificationId(String alertId) {
    var h = 0x811c9dc5;
    for (final unit in alertId.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h & 0x7fffffff;
  }

  Future<void> _syncOsNotifications(NotificationBusSnapshot snap) async {
    // Alerts whose OS-scheduled notification already fired while the app was
    // closed: record them as delivered so they are not posted a second time.
    // A fired digest reports all of its alert ids in one field.
    final firedIds = {
      for (final raw
          in await ParabolaPlatformService.instance.consumeFiredScheduledAlertIds())
        ...raw.split(kAlertIdSeparator).where((id) => id.isNotEmpty),
    };
    if (firedIds.isNotEmpty) {
      try {
        ParabolaBridge().markNotificationsDelivered(firedIds.toList());
      } catch (_) {}
    }

    final hasWork = snap.dueNow.any((a) =>
            !a.dismissed && !a.delivered && !firedIds.contains(a.id)) ||
        snap.upcomingSchedule.any((a) => !a.dismissed && !a.delivered);
    if (!hasWork) {
      // Nothing left to deliver: drop anything still pending from before.
      await ParabolaPlatformService.instance.cancelAllScheduledNotifications();
      return;
    }

    // Android 13+ needs a runtime permission; without it every post is
    // silently dropped. Ask (and wait) before posting, and leave alerts
    // undelivered while notifications are blocked.
    final allowed =
        await ParabolaPlatformService.instance.ensureNotificationPermission();
    _osNotificationsBlocked = !allowed;
    if (!allowed) return;

    final digest = digestModeFor(snap);
    final due = [
      for (final item in snap.dueNow)
        if (!item.dismissed && !item.delivered && !firedIds.contains(item.id))
          item,
    ];
    final deliveredIds = <String>[];
    for (final n in planDueNow(due, digest: digest)) {
      final ok =
          await ParabolaPlatformService.instance.dispatchLocalNotification(
        title: n.title,
        body: n.body,
        deepLinkUri: n.deepLinkUri,
        notificationId: osNotificationId(n.key),
      );
      if (ok) deliveredIds.addAll(n.alertIds);
    }
    if (deliveredIds.isNotEmpty) {
      try {
        ParabolaBridge().markNotificationsDelivered(deliveredIds);
      } catch (_) {}
    }

    // Rebuild the whole schedule: grouping changes as alerts come and go,
    // and a stale single alert must not fire beside its day's digest.
    await ParabolaPlatformService.instance.cancelAllScheduledNotifications();
    final pending = [
      for (final item in snap.upcomingSchedule)
        if (!item.dismissed && !item.delivered) item,
    ];
    for (final n in planScheduled(pending,
        digest: digest, nowUtc: DateTime.now().toUtc())) {
      await ParabolaPlatformService.instance.scheduleLocalNotification(
        notificationId: osNotificationId(n.key),
        title: n.title,
        body: n.body,
        triggerAtUtc: n.triggerAtUtc!,
        deepLinkUri: n.deepLinkUri,
        alertId: n.alertIdField,
      );
    }
  }

  Future<bool> dismiss(String alertId) async {
    if (!ParabolaBridge.isAvailable) return false;
    final ok = ParabolaBridge().dismissNotification(alertId);
    if (ok) {
      await evaluateNow(dispatchOsAlerts: false);
    }
    return ok;
  }

  Future<bool> snooze(String alertId, {int hours = 24}) async {
    if (!ParabolaBridge.isAvailable) return false;
    final ok = ParabolaBridge().snoozeNotification(alertId, hours: hours);
    if (ok) {
      await evaluateNow(dispatchOsAlerts: false);
    }
    return ok;
  }

  Future<NotificationPreferences?> updatePreferences(
    NotificationPreferences prefs,
  ) async {
    if (!ParabolaBridge.isAvailable) return null;
    final updated = ParabolaBridge().updateNotificationPreferences(prefs);
    await evaluateNow(dispatchOsAlerts: false);
    return updated;
  }

  Future<bool> setChartSubscription({
    required String caseId,
    required String chartId,
    required bool enabled,
    int? leadDays,
  }) async {
    if (!ParabolaBridge.isAvailable) return false;
    final ok = ParabolaBridge().setChartAlertSubscription(
      caseId: caseId,
      chartId: chartId,
      enabled: enabled,
      leadDays: leadDays,
    );
    if (ok) {
      await evaluateNow(dispatchOsAlerts: false);
    }
    return ok;
  }

  /// Turns alerts on or off for several charts at once (e.g. every person in
  /// a case), re-evaluating once at the end.
  Future<int> setChartSubscriptions({
    required String caseId,
    required Map<String, bool> enabledByChartId,
  }) async {
    if (!ParabolaBridge.isAvailable) return 0;
    var changed = 0;
    for (final e in enabledByChartId.entries) {
      if (ParabolaBridge().setChartAlertSubscription(
        caseId: caseId,
        chartId: e.key,
        enabled: e.value,
      )) {
        changed++;
      }
    }
    if (changed > 0) await evaluateNow(dispatchOsAlerts: false);
    return changed;
  }

  /// Which alert types one person gets; null follows the global defaults.
  Future<bool> setChartCategories({
    required String caseId,
    required String chartId,
    List<String>? categories,
  }) async {
    if (!ParabolaBridge.isAvailable) return false;
    final ok = ParabolaBridge().setChartAlertCategories(
      caseId: caseId,
      chartId: chartId,
      categories: categories,
    );
    if (ok) await evaluateNow(dispatchOsAlerts: false);
    return ok;
  }
}
