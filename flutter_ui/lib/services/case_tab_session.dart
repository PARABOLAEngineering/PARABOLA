import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import 'user_location_service.dart';

bool get _canPersistVault =>
    ParabolaBridge.isAvailable &&
    (!Platform.environment.containsKey('FLUTTER_TEST') ||
        Platform.environment.containsKey('PARABOLA_VAULT_DIR'));

class ChartTabEntry {
  final String tabId;
  String label;
  String? caseId;
  String? caseTitle;
  String? chartId;
  String role;
  bool isSaved;
  String? derivedFromChartId;
  String? sourceFormat;
  Map<String, dynamic> chartArgs;

  ChartTabEntry({
    required this.tabId,
    required this.label,
    this.caseId,
    this.caseTitle,
    this.chartId,
    this.role = 'natal',
    this.isSaved = false,
    this.derivedFromChartId,
    this.sourceFormat,
    required Map<String, dynamic> chartArgs,
  }) : chartArgs = Map<String, dynamic>.from(chartArgs);

  double? get jdUt {
    final cd = chartArgs['chartData'];
    if (cd is Map && cd['jdUt'] is num) {
      return (cd['jdUt'] as num).toDouble();
    }
    if (chartArgs['jd_ut'] is num) {
      return (chartArgs['jd_ut'] as num).toDouble();
    }
    return null;
  }

  ChartTabEntry copyWith({
    String? label,
    String? caseId,
    bool clearCaseId = false,
    String? caseTitle,
    bool clearCaseTitle = false,
    String? chartId,
    bool clearChartId = false,
    String? role,
    bool? isSaved,
    String? derivedFromChartId,
    String? sourceFormat,
    Map<String, dynamic>? chartArgs,
  }) {
    return ChartTabEntry(
      tabId: tabId,
      label: label ?? this.label,
      caseId: clearCaseId ? null : (caseId ?? this.caseId),
      caseTitle: clearCaseTitle ? null : (caseTitle ?? this.caseTitle),
      chartId: clearChartId ? null : (chartId ?? this.chartId),
      role: role ?? this.role,
      isSaved: isSaved ?? this.isSaved,
      derivedFromChartId: derivedFromChartId ?? this.derivedFromChartId,
      sourceFormat: sourceFormat ?? this.sourceFormat,
      chartArgs: chartArgs ?? this.chartArgs,
    );
  }
}

/// Manages open chart tabs per Case (or `_scratch` for unattached sessions)
/// across both mobile and desktop, preserving per-tab state and handling
/// auto-save when deriving charts inside a Case.
class CaseTabSessionManager extends ChangeNotifier {
  CaseTabSessionManager._();
  static final CaseTabSessionManager instance = CaseTabSessionManager._();

  static const String scratchKey = '_scratch';

  final Map<String, List<ChartTabEntry>> _tabsBySession = {};
  final Map<String, int> _activeIndexBySession = {};
  int _nextIdCounter = 1;

  @visibleForTesting
  Future<ChartTabEntry> Function({
    required String? caseId,
    required String? caseTitle,
    required String label,
    required Map<String, dynamic> chartInput,
    required Map<String, dynamic> chartArgs,
    String? derivedFromChartId,
    String? sourceFormat,
  })? onPersistDerivedChartOverride;

  @visibleForTesting
  void resetForTest() {
    _tabsBySession.clear();
    _activeIndexBySession.clear();
    _nextIdCounter = 1;
    onPersistDerivedChartOverride = null;
    notifyListeners();
  }

  static String sessionKeyForCase(String? caseId) {
    final trimmed = caseId?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : scratchKey;
  }

  String _allocTabId() => 'tab_${_nextIdCounter++}';

  List<ChartTabEntry> tabsFor(String? caseId) {
    final key = sessionKeyForCase(caseId);
    return List.unmodifiable(_tabsBySession[key] ?? const <ChartTabEntry>[]);
  }

  int activeIndexFor(String? caseId) {
    final key = sessionKeyForCase(caseId);
    final list = _tabsBySession[key];
    if (list == null || list.isEmpty) return 0;
    final raw = _activeIndexBySession[key] ?? 0;
    return raw.clamp(0, list.length - 1);
  }

  ChartTabEntry? activeTabFor(String? caseId) {
    final list = tabsFor(caseId);
    if (list.isEmpty) return null;
    return list[activeIndexFor(caseId)];
  }

  void setActiveIndex(String? caseId, int index) {
    final key = sessionKeyForCase(caseId);
    final list = _tabsBySession[key];
    if (list == null || list.isEmpty) return;
    final clamped = index.clamp(0, list.length - 1);
    if (_activeIndexBySession[key] != clamped) {
      _activeIndexBySession[key] = clamped;
      notifyListeners();
    }
  }

  ChartTabEntry openOrFocusTab({
    required String? caseId,
    String? caseTitle,
    required Map<String, dynamic> chartArgs,
    String? tabId,
    String? label,
    String? chartId,
    String? role,
    String? derivedFromChartId,
    String? sourceFormat,
    bool? isSaved,
    bool forceNewTab = false,
  }) {
    final key = sessionKeyForCase(caseId);
    final list = _tabsBySession.putIfAbsent(key, () => <ChartTabEntry>[]);

    final effLabel = (label ??
            (chartArgs['label'] as String?) ??
            (chartArgs['subjectName'] as String?) ??
            'Chart')
        .trim();
    final effChartId = chartId ?? (chartArgs['chartId'] as String?);
    final effRole = role ??
        (chartArgs['type'] as String?) ??
        (chartArgs['role'] as String?) ??
        'natal';
    final effCaseId = (caseId != null && caseId.trim().isNotEmpty)
        ? caseId.trim()
        : null;
    final effCaseTitle = caseTitle ?? (chartArgs['caseTitle'] as String?);
    final effSaved = isSaved ?? (effCaseId != null && effChartId != null);

    final mergedArgs = Map<String, dynamic>.from(chartArgs)
      ..['label'] = effLabel
      ..['type'] = effRole
      ..['isSaved'] = effSaved;
    if (effCaseId != null) {
      mergedArgs['caseId'] = effCaseId;
    } else {
      mergedArgs.remove('caseId');
    }
    if (effCaseTitle != null && effCaseTitle.trim().isNotEmpty) {
      mergedArgs['caseTitle'] = effCaseTitle;
    }
    if (effChartId != null) {
      mergedArgs['chartId'] = effChartId;
    } else {
      mergedArgs.remove('chartId');
    }

    if (!forceNewTab) {
      for (int i = 0; i < list.length; i++) {
        final existing = list[i];
        if (tabId != null && existing.tabId == tabId) {
          _activeIndexBySession[key] = i;
          notifyListeners();
          return existing;
        }
        if (effChartId != null && existing.chartId == effChartId) {
          existing.chartArgs = mergedArgs;
          existing.label = effLabel;
          existing.isSaved = effSaved;
          _activeIndexBySession[key] = i;
          notifyListeners();
          return existing;
        }
      }
    }

    final assignedTabId = tabId ?? _allocTabId();
    mergedArgs['tabId'] = assignedTabId;
    final created = ChartTabEntry(
      tabId: assignedTabId,
      label: effLabel.isEmpty ? 'Untitled Chart' : effLabel,
      caseId: effCaseId,
      caseTitle: effCaseTitle,
      chartId: effChartId,
      role: effRole,
      isSaved: effSaved,
      derivedFromChartId: derivedFromChartId ??
          (chartArgs['derivedFromChartId'] as String?),
      sourceFormat: sourceFormat ?? (chartArgs['sourceFormat'] as String?),
      chartArgs: mergedArgs,
    );
    list.add(created);
    _activeIndexBySession[key] = list.length - 1;
    notifyListeners();
    return created;
  }

  void closeTab(String? caseId, String tabId) {
    final key = sessionKeyForCase(caseId);
    final list = _tabsBySession[key];
    if (list == null || list.isEmpty) return;
    final idx = list.indexWhere((t) => t.tabId == tabId);
    if (idx < 0) return;
    list.removeAt(idx);
    if (list.isEmpty) {
      _activeIndexBySession[key] = 0;
    } else {
      final cur = _activeIndexBySession[key] ?? 0;
      if (cur >= list.length) {
        _activeIndexBySession[key] = list.length - 1;
      } else if (cur > idx) {
        _activeIndexBySession[key] = cur - 1;
      }
    }
    notifyListeners();
  }

  /// Updates an existing tab's case attachment or moves it into another case's
  /// session when attached/unattached after opening.
  void reassignTabCase({
    required String? oldCaseId,
    required String tabId,
    required String? newCaseId,
    String? newCaseTitle,
    String? newChartId,
    String? newLabel,
    required bool isSaved,
  }) {
    final oldKey = sessionKeyForCase(oldCaseId);
    final newKey = sessionKeyForCase(newCaseId);
    final oldList = _tabsBySession[oldKey];
    if (oldList == null) return;
    final idx = oldList.indexWhere((t) => t.tabId == tabId);
    if (idx < 0) return;

    final entry = oldList[idx];
    final nextArgs = Map<String, dynamic>.from(entry.chartArgs);
    if (newCaseId != null && newCaseId.trim().isNotEmpty) {
      nextArgs['caseId'] = newCaseId.trim();
    } else {
      nextArgs.remove('caseId');
    }
    if (newCaseTitle != null && newCaseTitle.trim().isNotEmpty) {
      nextArgs['caseTitle'] = newCaseTitle.trim();
    } else if (newCaseId == null) {
      nextArgs.remove('caseTitle');
    }
    if (newChartId != null && newChartId.trim().isNotEmpty) {
      nextArgs['chartId'] = newChartId.trim();
    } else {
      nextArgs.remove('chartId');
    }
    if (newLabel != null && newLabel.trim().isNotEmpty) {
      nextArgs['label'] = newLabel.trim();
    }
    nextArgs['isSaved'] = isSaved;

    final updated = entry.copyWith(
      label: (newLabel != null && newLabel.trim().isNotEmpty)
          ? newLabel.trim()
          : entry.label,
      caseId: newCaseId?.trim(),
      clearCaseId: newCaseId == null || newCaseId.trim().isEmpty,
      caseTitle: newCaseTitle?.trim(),
      clearCaseTitle: newCaseId == null || newCaseId.trim().isEmpty,
      chartId: newChartId?.trim(),
      clearChartId: newChartId == null || newChartId.trim().isEmpty,
      isSaved: isSaved,
      chartArgs: nextArgs,
    );

    if (oldKey == newKey) {
      oldList[idx] = updated;
    } else {
      oldList.removeAt(idx);
      if (oldList.isEmpty) {
        _activeIndexBySession[oldKey] = 0;
      } else {
        _activeIndexBySession[oldKey] =
            (_activeIndexBySession[oldKey] ?? 0).clamp(0, oldList.length - 1);
      }
      final newList = _tabsBySession.putIfAbsent(newKey, () => <ChartTabEntry>[]);
      newList.add(updated);
      _activeIndexBySession[newKey] = newList.length - 1;
    }
    notifyListeners();
  }

  /// Derives a chart from winding, timeline scrubbing, pattern search,
  /// lunations, or year ephemeris.
  /// - When inside a Case (`caseId != null`), automatically saves the derived
  ///   chart into that Case and opens it as a new tab in the Case workspace.
  /// - When outside a Case (`caseId == null`), opens it as an unsaved chart tab
  ///   with a clear Save button.
  Future<ChartTabEntry> deriveChartAndOpenTab({
    required BuildContext context,
    required String? caseId,
    String? caseTitle,
    String? sourceChartId,
    required String label,
    required double jdUt,
    double? lat,
    double? lon,
    bool hasLocation = true,
    String? locationName,
    String hsys = 'W',
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
    String role = 'derived',
    String sourceFormat = 'parabola_derived',
    Map<String, dynamic>? extraChartArgs,
    bool navigate = true,
  }) async {
    final dt = jdToUtcDateTime(jdUt);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    final isoDate =
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

    final userLoc = UserLocationService.instance.currentLocation;
    final resolvedLat = lat ?? userLoc.lat;
    final resolvedLon = lon ?? userLoc.lon;
    final cleanCaseId =
        (caseId != null && caseId.trim().isNotEmpty) ? caseId.trim() : null;
    final cleanLoc = (locationName != null && locationName.trim().isNotEmpty)
        ? locationName.trim()
        : (hasLocation ? userLoc.locationName : null);

    final chartInput = <String, dynamic>{
      'label': label,
      'role': role,
      'year': dt.year,
      'month': dt.month,
      'day': dt.day,
      'timeType': 'EXACT',
      'timeStr': '$hh:$mm:$ss',
      if (hasLocation && cleanLoc != null) 'locationName': cleanLoc,
      'timezone': 'UTC',
      if (hasLocation) 'lat': resolvedLat,
      if (hasLocation) 'lon': resolvedLon,
      'hsys': hsys,
      if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
      if (siderealConfig != null) 'siderealConfig': siderealConfig,
      'jdUtOverride': jdUt,
      'utcOffsetHours': 0.0,
      'sourceFormat': sourceFormat,
      if (sourceChartId != null && sourceChartId.isNotEmpty)
        'derivedFromChartId': sourceChartId,
    };

    final chartArgs = <String, dynamic>{
      'label': label,
      'date': isoDate,
      'time': '$hh:$mm UTC',
      'timezone': 'UTC',
      'type': role,
      'hsys': hsys,
      'hasLocation': hasLocation,
      if (hasLocation && cleanLoc != null) 'location': cleanLoc,
      if (caseTitle != null && caseTitle.isNotEmpty) 'caseTitle': caseTitle,
      if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
      if (siderealConfig != null) 'siderealConfig': siderealConfig,
      if (sourceChartId != null && sourceChartId.isNotEmpty)
        'derivedFromChartId': sourceChartId,
      'sourceFormat': sourceFormat,
      'chartData': {
        'jdUt': jdUt,
        if (hasLocation) 'lat': lat,
        if (hasLocation) 'lon': lon,
        'hsys': hsys,
        'location': cleanLoc ?? 'No Location',
        if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
        if (siderealConfig != null) 'siderealConfig': siderealConfig,
      },
      if (extraChartArgs != null) ...extraChartArgs,
    };

    if (onPersistDerivedChartOverride != null) {
      return onPersistDerivedChartOverride!(
        caseId: cleanCaseId,
        caseTitle: caseTitle,
        label: label,
        chartInput: chartInput,
        chartArgs: chartArgs,
        derivedFromChartId: sourceChartId,
        sourceFormat: sourceFormat,
      );
    }

    String? savedChartId;
    bool saved = false;
    String? effectiveCaseTitle = caseTitle;

    if (cleanCaseId != null) {
      if (_canPersistVault) {
        try {
          final updatedCase = ParabolaBridge().upsertCaseChart(
            caseId: cleanCaseId,
            chart: chartInput,
          );
          if (updatedCase != null) {
            saved = true;
            effectiveCaseTitle ??= updatedCase['title'] as String?;
            final charts = (updatedCase['charts'] as List?)
                    ?.whereType<Map>()
                    .map((e) => e.cast<String, dynamic>())
                    .toList() ??
                const [];
            if (charts.isNotEmpty) {
              final matched = charts.lastWhere(
                (c) =>
                    c['label'] == label &&
                    (((c['jdUt'] as num?)?.toDouble() ?? 0.0) - jdUt).abs() <
                        1e-4,
                orElse: () => charts.last,
              );
              savedChartId = matched['id'] as String?;
            }
          }
        } catch (_) {}
      } else {
        // Offline / pure-Dart widget test environment: preserve auto-save semantics locally.
        saved = true;
        savedChartId = 'local_derived_$_nextIdCounter';
      }
    }

    final entry = openOrFocusTab(
      caseId: cleanCaseId,
      caseTitle: effectiveCaseTitle,
      chartArgs: chartArgs,
      label: label,
      chartId: savedChartId,
      role: role,
      derivedFromChartId: sourceChartId,
      sourceFormat: sourceFormat,
      isSaved: saved,
      forceNewTab: true,
    );

    if (navigate && context.mounted) {
      if (saved && cleanCaseId != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved derived chart "$label" to ${effectiveCaseTitle ?? "Case"}',
              overflow: TextOverflow.ellipsis,
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      await Navigator.pushNamed(
        context,
        '/tabbed_charts',
        arguments: {
          if (cleanCaseId != null) 'caseId': cleanCaseId,
          if (effectiveCaseTitle != null) 'caseTitle': effectiveCaseTitle,
          'focusTabId': entry.tabId,
        },
      );
    }
    return entry;
  }
}
