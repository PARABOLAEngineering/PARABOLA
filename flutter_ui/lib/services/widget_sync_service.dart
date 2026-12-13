import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

import '../ffi_bridge.dart';
import '../theme.dart' show kChartWallpaperPresets;
import 'platform_service.dart';

/// Synchronizes active and saved OS widget timelines (`parabola-widget-v1`)
/// with Android AppWidgets, iOS/macOS WidgetKit App Groups, and Windows
/// `%LOCALAPPDATA%\PARABOLA\widgets\`.
class WidgetSyncService {
  WidgetSyncService._();
  static final WidgetSyncService instance = WidgetSyncService._();

  Future<bool> syncWidget(
    Map<String, dynamic> configOrId, {
    int hours = 24,
  }) async {
    try {
      final widgetId =
          configOrId['id']?.toString() ?? configOrId['presetId']?.toString();
      final bundle = ParabolaBridge().computeWidgetTimeline(
        widgetId: configOrId.containsKey('mode') ? null : widgetId,
        config: configOrId.containsKey('mode') ? configOrId : null,
        hours: hours,
      );
      return await syncBundles([bundle]);
    } catch (_) {
      return false;
    }
  }

  Future<bool> syncAllActiveWidgets({int hours = 24}) async {
    try {
      final bridge = ParabolaBridge();
      final saved = bridge.listWidgetConfigs();
      final targets = saved.isNotEmpty
          ? saved
          : [
              {'id': 'preset_daily_panchanga', 'presetId': 'daily_panchanga'},
              {'id': 'preset_daily_sky_pulse', 'presetId': 'daily_sky_pulse'},
              {
                'id': 'preset_rahu_kaal_muhurta',
                'presetId': 'rahu_kaal_muhurta',
              },
            ];

      final bundles = <Map<String, dynamic>>[];
      for (final target in targets.take(6)) {
        try {
          final isFullConfig = target.containsKey('mode');
          final b = bridge.computeWidgetTimeline(
            widgetId: isFullConfig ? null : target['id']?.toString(),
            config: isFullConfig ? target : null,
            hours: hours,
          );
          bundles.add(b);
        } catch (_) {}
      }
      if (bundles.isEmpty) return false;
      return await syncBundles(bundles);
    } catch (_) {
      return false;
    }
  }

  Future<bool> syncBundles(List<Map<String, dynamic>> bundles) async {
    if (bundles.isEmpty) return false;
    final primary = bundles.first;
    final entries = (primary['entries'] as List?) ?? const [];
    final firstSnap = entries.isNotEmpty && entries.first is Map
        ? (entries.first as Map).cast<String, dynamic>()
        : const <String, dynamic>{};

    final adaptiveCard = firstSnap.isNotEmpty
        ? ParabolaBridge().exportWidgetAdaptiveCard(
            widgetId: firstSnap['widgetId']?.toString(),
          )
        : const <String, dynamic>{};

    final payload = <String, dynamic>{
      'schemaVersion': 'parabola-widget-v1',
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'widgets': bundles,
      'adaptiveCard': adaptiveCard,
      'watch': ?_watchSnapshot(),
    };
    await ParabolaPlatformService.instance.setWidgetWallpaper(
      await _wallpaperPng(firstSnap['wallpaperId']?.toString()),
    );
    return ParabolaPlatformService.instance.syncWidgetTimeline(payload);
  }

  /// The `parabola-watch-v1` snapshot for Wear OS / Apple Watch, computed by
  /// the core (src/watch.rs; schema in docs/WATCH_INTEGRATIONS.md).
  static Map<String, dynamic>? _watchSnapshot() {
    try {
      return ParabolaBridge().computeWatchSnapshot();
    } catch (_) {
      return null;
    }
  }

  /// Starts handling commands from a paired watch (refresh, open on phone,
  /// follow a chart) and applies any that arrived while the app was closed.
  Future<void> attachWatch() async {
    ParabolaPlatformService.instance.onWatchCommands = drainWatchCommands;
    await drainWatchCommands();
  }

  Future<void> drainWatchCommands() async {
    final commands = await ParabolaPlatformService.instance.consumeWatchCommands();
    var resync = false;
    for (final json in commands) {
      try {
        final out = ParabolaBridge().applyWatchCommand(json);
        if (out['action'] == 'resync') resync = true;
        final link = out['deepLink']?.toString();
        if (out['action'] == 'open' && link != null) {
          ParabolaPlatformService.instance.deliverIncomingLink(link);
        }
      } catch (_) {}
    }
    if (resync) await syncAllActiveWidgets();
  }

  /// The wallpaper photo downscaled to 720 px wide, as PNG; null for none
  /// (gradient-only presets fall back to the theme surface on native widgets).
  static Future<Uint8List?> _wallpaperPng(String? id) async {
    final asset = kChartWallpaperPresets
        .where((p) => p.id == id)
        .firstOrNull
        ?.assetPath;
    if (asset == null) return null;
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 720,
      );
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      return png?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
