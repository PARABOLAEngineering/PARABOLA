import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb;

import '../ffi_bridge.dart';
import 'platform_service.dart';

typedef ChartWheelChannel = Future<Object?> Function(String method, [Object? args]);
typedef ChartWheelDispatch = Future<dynamic> Function(Map<String, dynamic> command);

/// Feeds the chart-wheel home-screen widgets (docs/LIVE_CHART_WIDGET.md, "Mobile widgets").
///
/// * Android renders on demand in the widget itself (JNI into the Rust core), so the app only
///   stores the config and asks for a redraw, which also picks up a vault unlocked in the app.
/// * iOS WidgetKit can't reach the vault, so the app pre-renders a timeline (light and dark PNGs
///   per entry) into the App Group; the widget shows them on schedule until the next app run.
///
/// Config keys are `RenderChartWheelPng` fields: `case_id`, `chart_id`, `now_sky`, `transits`,
/// `aspects`, `privacy_mode`.
class ChartWheelWidgetSync {
  ChartWheelWidgetSync({ChartWheelChannel? channel, ChartWheelDispatch? dispatch, bool? isIOS})
      : _channel = channel ?? ParabolaPlatformService.instance.chartWheelWidget,
        _dispatch = dispatch ?? ((c) => ParabolaBridge().dispatchIntentAsync(c)),
        _isIOS = isIOS ?? (!kIsWeb && Platform.isIOS);

  static final ChartWheelWidgetSync instance = ChartWheelWidgetSync();

  final ChartWheelChannel _channel;
  final ChartWheelDispatch _dispatch;
  final bool _isIOS;

  /// Pixel size of the iOS frames: systemLarge is ~364 pt, at 2x on most iPads and iPhones.
  static const int iosSize = 720;

  /// Frames per theme; about 120–200 KB each at [iosSize], so 2 x 24 stays under ~10 MB.
  static const int maxFrames = 24;
  static const double horizonMinutes = 12 * 60;
  static const double minStepMinutes = 30;

  Future<Map<String, dynamic>> loadConfig() async {
    final raw = await _channel('getChartWheelWidgetConfig');
    try {
      final m = jsonDecode(raw is String ? raw : '{}');
      return m is Map ? m.cast<String, dynamic>() : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// Stores [config] and redraws the widgets with it.
  Future<bool> saveConfig(Map<String, dynamic> config) async {
    await _channel('setChartWheelWidgetConfig', jsonEncode(config));
    // Android's save already redraws; iOS needs a fresh timeline.
    return _isIOS ? syncIosTimeline(config) : true;
  }

  /// Called when the app runs: Android redraws, iOS re-renders its timeline if a widget is placed.
  Future<bool> refresh() async {
    if (!_isIOS) return await _channel('refreshChartWheelWidgets') == true;
    if (await _channel('chartWheelWidgetInstalled') != true) return false;
    return syncIosTimeline(await loadConfig());
  }

  /// Frame count and spacing for a wheel whose first frame changes after [firstStepMinutes]
  /// (null for a static natal wheel): one frame per visible change, at least [minStepMinutes]
  /// apart, covering [horizonMinutes], at most [maxFrames].
  static ({int count, double stepMinutes}) plan(double? firstStepMinutes) {
    if (firstStepMinutes == null) return (count: 1, stepMinutes: 0);
    final step = math.max(firstStepMinutes, minStepMinutes);
    return (count: math.min(maxFrames, (horizonMinutes / step).ceil() + 1), stepMinutes: step);
  }

  static int jdToEpochMs(double jd) => ((jd - 2440587.5) * 86400000).round();

  /// Where a tap goes: the chart in its case, or Here & Now for the sky (same rule as Android).
  static String deepLink(Map<String, dynamic> config) {
    final caseId = (config['case_id'] ?? '').toString().trim();
    if (caseId.isEmpty || config['now_sky'] == true) {
      return 'parabola://v1/open?feature=here_and_now';
    }
    final chartId = (config['chart_id'] ?? '').toString().trim();
    final c = Uri.encodeComponent(caseId);
    return chartId.isEmpty
        ? 'parabola://v1/case/$c'
        : 'parabola://v1/cases/$c/charts/${Uri.encodeComponent(chartId)}';
  }

  /// Renders the timeline in light and dark and hands it to the WidgetKit extension.
  Future<bool> syncIosTimeline(Map<String, dynamic> config, {double? startJd}) async {
    try {
      final lang = PlatformDispatcher.instance.locale.languageCode == 'es' ? 'es' : 'en';
      final base = <String, dynamic>{...config, 'size': iosSize, 'lang': lang, 'jd_ut': ?startJd};
      // Positions only, to learn how soon the wheel changes.
      final probe = _frame(await _dispatch({
        'RenderChartWheelPng': {...base, 'skip_png': true},
      }));
      if (probe == null) return false;
      final t0 = (probe['generated_jd'] as num).toDouble();
      final next = (probe['next_change_jd'] as num?)?.toDouble();
      final p = plan(next == null ? null : (next - t0) * 1440);
      Future<List<Map<String, dynamic>>> timeline(String theme) async => _frames(await _dispatch({
            'RenderChartWheelTimeline': {
              ...base,
              'jd_ut': t0,
              'theme': theme,
              'count': p.count,
              if (p.count > 1) 'step_minutes': p.stepMinutes,
            },
          }));
      final light = await timeline('cupertino_light');
      final dark = await timeline('cupertino_dark');
      final n = math.min(light.length, dark.length);
      if (n == 0) return false;
      final frames = [
        for (var i = 0; i < n; i++)
          {
            'date': jdToEpochMs((light[i]['generated_jd'] as num).toDouble()),
            'summary': light[i]['summary'] ?? '',
            'light': base64Decode(light[i]['png_base64'] as String),
            'dark': base64Decode(dark[i]['png_base64'] as String),
          },
      ];
      return await _channel('setChartWheelFrames', {
            'frames': frames,
            'deepLink': deepLink(config),
            'vaultLocked': probe['vault_locked'] == true,
          }) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic>? _frame(dynamic res) => switch (res) {
        {'ChartWheelRendered': {'frame': final Map f}} => f.cast<String, dynamic>(),
        _ => null,
      };

  static List<Map<String, dynamic>> _frames(dynamic res) => switch (res) {
        {'ChartWheelTimeline': {'frames': final List list}} => [
            for (final f in list)
              if (f is Map) f.cast<String, dynamic>(),
          ],
        _ => const [],
      };
}
