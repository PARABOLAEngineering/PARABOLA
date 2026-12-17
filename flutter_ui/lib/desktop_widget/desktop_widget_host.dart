import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Desktop chart-widget plumbing shared by the widget process and the main app:
/// the native window channel, the running-widget registry, launching/stopping
/// widget processes and the Linux autostart entry. See docs/LIVE_CHART_WIDGET.md.
class DesktopWidgetHost {
  DesktopWidgetHost._();

  static const String flag = '--parabola-widget';
  static const MethodChannel _channel = MethodChannel('parabola/desktop_widget');

  static bool get isDesktop =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// `null` when not in widget mode; '' for `--parabola-widget` without an id.
  static String? widgetIdFromArgs(List<String> args) {
    for (final a in args) {
      if (a == flag) return '';
      if (a.startsWith('$flag=')) return a.substring(flag.length + 1).trim();
    }
    return null;
  }

  /// Sizes and places the native widget window. Returns how the runner placed
  /// it: layer_shell | keep_below | keep_below_unpositioned | tool_window |
  /// desktop_level, or 'none' when the runner has no widget support.
  static Future<String> configureWindow(Map<String, dynamic> cfg) async {
    try {
      final mode = await _channel.invokeMethod<String>('configure', {
        'width': (cfg['sizePx'] as num?)?.toInt() ?? 360,
        'height': (cfg['sizePx'] as num?)?.toInt() ?? 360,
        'anchor': cfg['anchor'] ?? 'top_right',
        'marginX': (cfg['marginX'] as num?)?.toInt() ?? 48,
        'marginY': (cfg['marginY'] as num?)?.toInt() ?? 48,
        'monitor': (cfg['monitor'] as num?)?.toInt() ?? -1,
      });
      return mode ?? 'none';
    } on MissingPluginException {
      return 'none';
    } on PlatformException {
      return 'none';
    }
  }

  // ─── Running registry: one small JSON file per live widget process ─────────

  static Directory get _runDir {
    final base = Platform.environment['XDG_RUNTIME_DIR'] ??
        Platform.environment['TMPDIR'] ??
        Directory.systemTemp.path;
    return Directory('$base${Platform.pathSeparator}parabola-widgets');
  }

  static File _runFile(String id) =>
      File('${_runDir.path}${Platform.pathSeparator}$id.json');

  static void markRunning(String id, String mode) {
    try {
      _runDir.createSync(recursive: true);
      _runFile(id).writeAsStringSync(jsonEncode({'pid': pid, 'mode': mode}));
    } catch (_) {}
  }

  static void markStopped(String id) {
    try {
      final f = _runFile(id);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  /// {pid, mode} of a running widget, or null. Stale files (dead pid) are removed.
  static Map<String, dynamic>? runningInfo(String id) {
    try {
      final f = _runFile(id);
      if (!f.existsSync()) return null;
      final info = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final p = (info['pid'] as num?)?.toInt() ?? 0;
      // shortcut: liveness is only checkable via /proc on Linux; elsewhere the
      // widget deletes its file on close, so a crash leaves it "running" until Stop.
      if (Platform.isLinux && !Directory('/proc/$p').existsSync()) {
        f.deleteSync();
        return null;
      }
      return info;
    } catch (_) {
      return null;
    }
  }

  static Future<void> launch(String id) async {
    await Process.start(Platform.resolvedExecutable, ['$flag=$id'],
        mode: ProcessStartMode.detached);
  }

  static void stop(String id) {
    final p = (runningInfo(id)?['pid'] as num?)?.toInt();
    if (p != null && p != pid) Process.killPid(p);
    markStopped(id);
  }

  /// Opens the full app (optionally on a case) as a separate process.
  static Future<void> openApp({String? caseId, String? route}) async {
    await Process.start(
        Platform.resolvedExecutable,
        [
          if (caseId != null && caseId.isNotEmpty) '--open-case=$caseId',
          if (route != null) ...['--new-window', '--window-route=$route'],
        ],
        mode: ProcessStartMode.detached);
  }

  // ─── Linux autostart (~/.config/autostart, XDG Autostart spec) ─────────────

  static File autostartFile(String id) {
    final env = Platform.environment;
    final cfg = env['XDG_CONFIG_HOME'] ?? '${env['HOME'] ?? ''}/.config';
    return File('$cfg/autostart/parabola-chart-widget-$id.desktop');
  }

  static String autostartEntry(String id, String name, String exe) {
    final quoted = '"${exe.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final safeName = name.replaceAll('\n', ' ');
    return '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=PARABOLA — $safeName\n'
        'Exec=$quoted $flag=$id\n'
        'NoDisplay=true\n'
        'X-GNOME-Autostart-enabled=true\n';
  }

  static File writeAutostart(String id, String name) {
    final f = autostartFile(id);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(autostartEntry(id, name, Platform.resolvedExecutable));
    return f;
  }

  /// Which placement this session can offer (for the settings UI, before launch).
  static String linuxSupportHint() {
    final env = Platform.environment;
    final desk = (env['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase();
    final wayland = (env['WAYLAND_DISPLAY'] ?? '').isNotEmpty ||
        env['XDG_SESSION_TYPE'] == 'wayland';
    if (!wayland) return 'x11';
    if (desk.contains('GNOME')) return 'gnome';
    return 'layer_shell';
  }
}
