import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Desktop (Linux, Windows, macOS) notification delivery that keeps working
/// after PARABOLA is closed, matching Android and iOS.
///
/// * **Linux** posts through the freedesktop `org.freedesktop.Notifications`
///   D-Bus service (`gdbus`, falling back to `notify-send`), and listens for
///   clicks so a notification opens its `parabola://` deep link. Future alerts
///   become systemd **user timers** (`Persistent=true`, so an alert that came
///   due while the machine was off fires at next login). Where there is no
///   user systemd (Flatpak/Snap sandboxes, non-systemd distros) it falls back
///   to in-process timers, which fire only while the app runs.
/// * **Windows** shows real toasts under PARABOLA's AppUserModelID (registered
///   by the native runner) and hands future alerts to the OS toast scheduler,
///   which survives app exit and reboot.
/// * **macOS** schedules through `UNUserNotificationCenter` natively; this
///   class only keeps the shared delivery ledger for it.
///
/// Every alert handed to an OS scheduler is recorded in a small ledger so the
/// next evaluation can mark it delivered instead of posting it twice — the
/// same contract as Android's `consumeFiredAlertIds`.
class DesktopNotifier {
  DesktopNotifier._();

  static final DesktopNotifier instance = DesktopNotifier._();

  static const String appName = 'PARABOLA';
  static const String desktopEntry = 'org.deptoftheunseen.PARABOLA';
  static const String defaultWindowsAumid = 'org.deptoftheunseen.PARABOLA';

  /// Set by the platform layer once the Windows runner reports the identity
  /// it registered (differs from the default for MSIX-packaged installs).
  String windowsAumid = defaultWindowsAumid;

  /// Asks the Windows runner for the AppUserModelID it registered (a Start
  /// menu shortcut for portable/installer builds, the package identity for
  /// MSIX). Toasts under an unregistered id are silently dropped by Windows.
  Future<String?> Function()? resolveWindowsAumid;
  bool _windowsIdentityResolved = false;

  Future<void> _ensureWindowsIdentity() async {
    if (_windowsIdentityResolved) return;
    _windowsIdentityResolved = true;
    try {
      final id = await resolveWindowsAumid?.call();
      if (id != null && id.isNotEmpty) windowsAumid = id;
    } catch (_) {}
  }

  /// Receives `parabola://` links from clicked Linux notifications.
  void Function(String deepLink)? onDeepLinkActivated;

  bool get _supported =>
      !kIsWeb &&
      (Platform.isLinux || Platform.isWindows || Platform.isMacOS) &&
      Platform.environment['FLUTTER_TEST'] != 'true';

  // MARK: - Immediate notifications

  /// Shows a notification now. Returns false when nothing could be shown.
  Future<bool> show({
    required int notificationId,
    required String title,
    required String body,
    String? deepLinkUri,
  }) async {
    if (!_supported) return false;
    if (Platform.isLinux) {
      return _linuxShow(title, body, deepLinkUri);
    }
    if (Platform.isWindows) {
      await _ensureWindowsIdentity();
      return _runPowerShell(_windowsPrelude() +
          _windowsShowScript(notificationId, title, body, deepLinkUri));
    }
    if (Platform.isMacOS) {
      // Last-resort path when the native plugin is unavailable.
      final script =
          'display notification ${_appleScriptString(body)} with title ${_appleScriptString(title)}';
      try {
        final res = await Process.run('osascript', ['-e', script]);
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  // MARK: - Scheduling

  final List<_PendingSchedule> _queue = [];
  Timer? _flushTimer;
  Completer<void>? _flushDone;

  /// Hands a future alert to the OS scheduler. Requests made in the same
  /// event-loop turn are batched into one systemd reload / one PowerShell run.
  /// Returns false when the OS scheduler is unavailable (the caller then
  /// falls back to an in-process timer).
  Future<bool> schedule({
    required int notificationId,
    required String title,
    required String body,
    required DateTime triggerAtUtc,
    String? deepLinkUri,
    String? alertId,
  }) async {
    if (!_supported || Platform.isMacOS) return false;
    if (Platform.isLinux && !await _linuxHasUserSystemd()) return false;
    final item = _PendingSchedule(
      notificationId: notificationId,
      title: title,
      body: body,
      triggerAtUtc: triggerAtUtc.toUtc(),
      deepLinkUri: deepLinkUri,
      alertId: alertId,
    );
    _queue.add(item);
    _flushDone ??= Completer<void>();
    final done = _flushDone!.future;
    _flushTimer ??= Timer(Duration.zero, _flush);
    await done;
    return item.ok;
  }

  Future<void> _flush() async {
    final batch = List<_PendingSchedule>.of(_queue);
    _queue.clear();
    _flushTimer = null;
    final done = _flushDone;
    _flushDone = null;
    try {
      if (Platform.isLinux) {
        await _linuxScheduleBatch(batch);
      } else if (Platform.isWindows) {
        await _windowsScheduleBatch(batch);
      }
      final ledger = await _readLedger();
      for (final item in batch.where((i) => i.ok)) {
        ledger[item.notificationId.toString()] = {
          'alertId': item.alertId ?? '',
          'whenMs': item.triggerAtUtc.millisecondsSinceEpoch,
        };
      }
      await _writeLedger(ledger);
    } catch (_) {
      // Items keep ok == false.
    } finally {
      done?.complete();
    }
  }

  /// Records an alert the native macOS scheduler accepted.
  Future<void> recordNativeSchedule({
    required int notificationId,
    required DateTime triggerAtUtc,
    String? alertId,
  }) async {
    if (!_supported) return;
    final ledger = await _readLedger();
    ledger[notificationId.toString()] = {
      'alertId': alertId ?? '',
      'whenMs': triggerAtUtc.toUtc().millisecondsSinceEpoch,
    };
    await _writeLedger(ledger);
  }

  Future<bool> cancel(int notificationId) async {
    if (!_supported) return true;
    final ledger = await _readLedger();
    ledger.remove(notificationId.toString());
    await _writeLedger(ledger);
    if (Platform.isLinux) return _linuxCancel([notificationId]);
    if (Platform.isWindows) {
      await _ensureWindowsIdentity();
      return _runPowerShell(
          _windowsPrelude() + _windowsCancelScript([notificationId]));
    }
    return true;
  }

  Future<bool> cancelAll() async {
    if (!_supported) return true;
    await _writeLedger({});
    if (Platform.isLinux) {
      final ids = await _linuxScheduledIds();
      return _linuxCancel(ids);
    }
    if (Platform.isWindows) {
      await _ensureWindowsIdentity();
      return _runPowerShell(_windowsPrelude() +
          r'foreach ($s in $n.GetScheduledToastNotifications()) { if ($s.Id -like "p*") { $n.RemoveFromSchedule($s) } }');
    }
    return true;
  }

  /// Alert ids whose OS-scheduled notification time has passed, i.e. the OS
  /// has shown it (or will within moments). Reading them clears them.
  Future<List<String>> consumeFiredAlertIds() async {
    if (!_supported) return const [];
    final ledger = await _readLedger();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final fired = <String>[];
    final firedNids = <int>[];
    ledger.removeWhere((key, value) {
      final when = (value['whenMs'] as num?)?.toInt() ?? 0;
      if (when > nowMs) return false;
      final id = (value['alertId'] ?? '').toString();
      if (id.isNotEmpty) fired.add(id);
      final nid = int.tryParse(key);
      if (nid != null) firedNids.add(nid);
      return true;
    });
    if (firedNids.isNotEmpty) {
      await _writeLedger(ledger);
      // Tidy the spent systemd units; the OS already removed spent toasts.
      if (Platform.isLinux) unawaited(_linuxCancel(firedNids));
    }
    return fired;
  }

  // MARK: - Ledger

  Directory get _stateDir {
    final env = Platform.environment;
    String base;
    if (Platform.isWindows) {
      base = '${env['LOCALAPPDATA'] ?? env['APPDATA'] ?? '.'}\\PARABOLA';
    } else if (Platform.isMacOS) {
      base = '${env['HOME'] ?? '.'}/Library/Application Support/PARABOLA';
    } else {
      final data = env['XDG_DATA_HOME'];
      base = (data != null && data.isNotEmpty)
          ? '$data/parabola'
          : '${env['HOME'] ?? '.'}/.local/share/parabola';
    }
    return Directory('$base${Platform.pathSeparator}notifications');
  }

  File get _ledgerFile =>
      File('${_stateDir.path}${Platform.pathSeparator}scheduled.json');

  Future<Map<String, Map<String, dynamic>>> _readLedger() async {
    try {
      final f = _ledgerFile;
      if (!await f.exists()) return {};
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return {};
      return raw.map((k, v) => MapEntry(
          k.toString(), (v is Map ? v.cast<String, dynamic>() : <String, dynamic>{})));
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeLedger(Map<String, Map<String, dynamic>> ledger) async {
    try {
      await _stateDir.create(recursive: true);
      final tmp = File('${_ledgerFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(ledger), flush: true);
      await tmp.rename(_ledgerFile.path);
    } catch (_) {}
  }

  // MARK: - Linux

  bool? _hasGdbus;
  bool? _hasUserSystemd;
  Process? _monitor;
  final Map<int, String> _linuxLinks = {};

  Future<bool> _linuxHas(String exe) async {
    try {
      final r = await Process.run('sh', ['-c', 'command -v $exe']);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _linuxHasUserSystemd() async {
    if (_hasUserSystemd != null) return _hasUserSystemd!;
    // Sandboxes cannot reach the host's user manager.
    if (File('/.flatpak-info').existsSync() ||
        (Platform.environment['SNAP'] ?? '').isNotEmpty) {
      return _hasUserSystemd = false;
    }
    try {
      final r = await Process.run('systemctl', ['--user', 'show-environment']);
      _hasUserSystemd = r.exitCode == 0;
    } catch (_) {
      _hasUserSystemd = false;
    }
    return _hasUserSystemd!;
  }

  Future<bool> _linuxShow(String title, String body, String? deepLink) async {
    _hasGdbus ??= await _linuxHas('gdbus');
    if (_hasGdbus!) {
      final hasLink = deepLink != null && deepLink.isNotEmpty;
      try {
        final r = await Process.run(
            'gdbus', _gdbusNotifyArgs(title, body, withOpenAction: hasLink));
        if (r.exitCode == 0) {
          final m = RegExp(r'\(uint32 (\d+),?\)').firstMatch(r.stdout.toString());
          final id = m == null ? null : int.tryParse(m.group(1)!);
          if (hasLink && id != null) {
            _linuxLinks[id] = deepLink;
            if (_linuxLinks.length > 200) {
              _linuxLinks.remove(_linuxLinks.keys.first);
            }
            unawaited(_ensureLinuxClickMonitor());
          }
          return true;
        }
      } catch (_) {}
    }
    try {
      final r = await Process.run('notify-send', [
        '-a',
        appName,
        '-i',
        desktopEntry,
        '--',
        title,
        body,
      ]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static List<String> _gdbusNotifyArgs(
    String title,
    String body, {
    required bool withOpenAction,
  }) =>
      [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.Notifications',
        '--object-path',
        '/org/freedesktop/Notifications',
        '--method',
        'org.freedesktop.Notifications.Notify',
        gvariantString(appName),
        '0',
        gvariantString(desktopEntry),
        gvariantString(title),
        gvariantString(body),
        withOpenAction ? "['default', 'Open']" : '@as []',
        "{'desktop-entry': <${gvariantString(desktopEntry)}>, 'urgency': <byte 1>}",
        'int32 -1',
      ];

  /// Watches for clicks on our notifications and routes their deep links
  /// into the app. One `gdbus monitor` per app run; it exits with the app.
  Future<void> _ensureLinuxClickMonitor() async {
    if (_monitor != null) return;
    try {
      final p = await Process.start('gdbus', [
        'monitor',
        '--session',
        '--dest',
        'org.freedesktop.Notifications',
        '--object-path',
        '/org/freedesktop/Notifications',
      ]);
      _monitor = p;
      final action = RegExp(r"ActionInvoked \(uint32 (\d+), '([^']*)'\)");
      p.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        final m = action.firstMatch(line);
        if (m == null) return;
        final link = _linuxLinks.remove(int.parse(m.group(1)!));
        if (link != null) onDeepLinkActivated?.call(link);
      }, onDone: () => _monitor = null);
      unawaited(p.stderr.drain<void>());
    } catch (_) {
      _monitor = null;
    }
  }

  String get _systemdUserDir {
    final env = Platform.environment;
    final cfg = env['XDG_CONFIG_HOME'];
    final base = (cfg != null && cfg.isNotEmpty) ? cfg : '${env['HOME']}/.config';
    return '$base/systemd/user';
  }

  static String _unitName(int nid) => 'parabola-alert-$nid';

  Future<void> _linuxScheduleBatch(List<_PendingSchedule> batch) async {
    if (batch.isEmpty) return;
    final unitDir = Directory(_systemdUserDir);
    final scriptDir = Directory('${_stateDir.path}/fire');
    await unitDir.create(recursive: true);
    await scriptDir.create(recursive: true);
    final timers = <String>[];
    for (final item in batch) {
      final name = _unitName(item.notificationId);
      final script = File('${scriptDir.path}/$name.sh');
      await script.writeAsString(linuxFireScript(
        title: item.title,
        body: item.body,
        deepLink: item.deepLinkUri,
      ));
      // OnCalendar takes an absolute UTC timestamp; Persistent=true catches up
      // alerts that came due while the machine was off or logged out.
      final t = item.triggerAtUtc;
      String two(int v) => v.toString().padLeft(2, '0');
      final cal = '${t.year}-${two(t.month)}-${two(t.day)} '
          '${two(t.hour)}:${two(t.minute)}:${two(t.second)} UTC';
      await File('${unitDir.path}/$name.service').writeAsString('''
[Unit]
Description=PARABOLA alert: ${_systemdSafe(item.title)}

[Service]
Type=oneshot
ExecStart=/bin/sh ${_systemdQuote(script.path)}
''');
      await File('${unitDir.path}/$name.timer').writeAsString('''
[Unit]
Description=PARABOLA alert timer

[Timer]
OnCalendar=$cal
Persistent=true
AccuracySec=30s
RemainAfterElapse=false

[Install]
WantedBy=timers.target
''');
      timers.add('$name.timer');
    }
    final reload = await Process.run('systemctl', ['--user', 'daemon-reload']);
    if (reload.exitCode != 0) return;
    final enable = await Process.run(
        'systemctl', ['--user', 'enable', '--now', ...timers]);
    if (enable.exitCode == 0) {
      for (final item in batch) {
        item.ok = true;
      }
    }
  }

  Future<List<int>> _linuxScheduledIds() async {
    final dir = Directory(_systemdUserDir);
    if (!await dir.exists()) return const [];
    final re = RegExp(r'^parabola-alert-(\d+)\.timer$');
    final out = <int>[];
    await for (final e in dir.list()) {
      final m = re.firstMatch(e.uri.pathSegments.last);
      if (m != null) out.add(int.parse(m.group(1)!));
    }
    return out;
  }

  Future<bool> _linuxCancel(List<int> nids) async {
    if (nids.isEmpty) return true;
    if (!await _linuxHasUserSystemd()) return true;
    try {
      final timers = nids.map((n) => '${_unitName(n)}.timer').toList();
      await Process.run('systemctl', ['--user', 'disable', '--now', ...timers]);
      for (final n in nids) {
        for (final ext in ['timer', 'service']) {
          final f = File('$_systemdUserDir/${_unitName(n)}.$ext');
          if (await f.exists()) await f.delete();
        }
        final s = File('${_stateDir.path}/fire/${_unitName(n)}.sh');
        if (await s.exists()) await s.delete();
      }
      await Process.run('systemctl', ['--user', 'daemon-reload']);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The shell script a systemd timer runs to show one alert. It prefers
  /// `notify-send` (with an Open action that opens the deep link when this
  /// libnotify supports `--wait`), then plain `gdbus`.
  @visibleForTesting
  static String linuxFireScript({
    required String title,
    required String body,
    String? deepLink,
  }) {
    final link = deepLink ?? '';
    final gdbus = _gdbusNotifyArgs(title, body, withOpenAction: false)
        .map(shellQuote)
        .join(' ');
    return '''#!/bin/sh
# Generated by PARABOLA: shows one scheduled alert.
T=${shellQuote(title)}
B=${shellQuote(body)}
L=${shellQuote(link)}
if command -v notify-send >/dev/null 2>&1; then
  if [ -n "\$L" ] && notify-send --help 2>/dev/null | grep -q -- '--wait'; then
    r=\$(notify-send -a $appName -i $desktopEntry --action=default=Open --wait -- "\$T" "\$B")
    [ "\$r" = "default" ] && command -v xdg-open >/dev/null 2>&1 && xdg-open "\$L"
  else
    notify-send -a $appName -i $desktopEntry -- "\$T" "\$B"
  fi
elif command -v gdbus >/dev/null 2>&1; then
  gdbus $gdbus >/dev/null
fi
exit 0
''';
  }

  // MARK: - Windows

  String _windowsPrelude() => '''
\$ErrorActionPreference = 'Stop'
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] > \$null
\$n = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier(${_psString(windowsAumid)})
function New-ParabolaToastXml([string]\$s) { \$x = New-Object Windows.Data.Xml.Dom.XmlDocument; \$x.LoadXml(\$s); return \$x }
''';

  String _windowsShowScript(
      int nid, String title, String body, String? deepLink) {
    return '''
\$t = [Windows.UI.Notifications.ToastNotification]::new((New-ParabolaToastXml ${_psString(windowsToastXml(title, body, deepLink))}))
\$t.Tag = ${_psString('p$nid')}
\$t.Group = 'parabola'
\$n.Show(\$t)
''';
  }

  String _windowsCancelScript(List<int> nids) {
    final ids = nids.map((n) => _psString('p$n')).join(',');
    return '''
\$ids = @($ids)
foreach (\$s in \$n.GetScheduledToastNotifications()) { if (\$ids -contains \$s.Id) { \$n.RemoveFromSchedule(\$s) } }
''';
  }

  Future<void> _windowsScheduleBatch(List<_PendingSchedule> batch) async {
    if (batch.isEmpty) return;
    await _ensureWindowsIdentity();
    if (await _runPowerShell(_windowsScheduleScript(batch))) {
      for (final item in batch) {
        item.ok = true;
      }
    }
  }

  String _windowsScheduleScript(List<_PendingSchedule> batch) {
    final buf = StringBuffer(_windowsPrelude())
      ..writeln(_windowsCancelScript(batch.map((b) => b.notificationId).toList()));
    for (final item in batch) {
      final whenMs = item.triggerAtUtc.millisecondsSinceEpoch;
      buf.writeln('''
\$s = [Windows.UI.Notifications.ScheduledToastNotification]::new((New-ParabolaToastXml ${_psString(windowsToastXml(item.title, item.body, item.deepLinkUri))}), [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$whenMs))
\$s.Id = ${_psString('p${item.notificationId}')}
\$s.Tag = ${_psString('p${item.notificationId}')}
\$s.Group = 'parabola'
\$n.AddToSchedule(\$s)
''');
    }
    return buf.toString();
  }

  /// The exact PowerShell scripts sent for one show, one scheduled alert and
  /// one cancel, for syntax checks in tests.
  @visibleForTesting
  List<String> debugWindowsScripts({
    required String title,
    required String body,
    String? deepLinkUri,
  }) =>
      [
        _windowsPrelude() + _windowsShowScript(42, title, body, deepLinkUri),
        _windowsScheduleScript([
          _PendingSchedule(
            notificationId: 42,
            title: title,
            body: body,
            triggerAtUtc: DateTime.utc(2030, 1, 2, 3, 4, 5),
            deepLinkUri: deepLinkUri,
          ),
        ]),
        _windowsPrelude() + _windowsCancelScript([42, 43]),
      ];

  /// Toast XML; a deep link makes the toast open it through the registered
  /// `parabola:` protocol when clicked.
  @visibleForTesting
  static String windowsToastXml(String title, String body, String? deepLink) {
    final launch = (deepLink != null && deepLink.isNotEmpty)
        ? ' activationType="protocol" launch="${xmlEscape(deepLink)}"'
        : '';
    return '<toast$launch><visual><binding template="ToastGeneric">'
        '<text>${xmlEscape(title)}</text><text>${xmlEscape(body)}</text>'
        '</binding></visual></toast>';
  }

  Future<bool> _runPowerShell(String script) async {
    try {
      // -EncodedCommand takes UTF-16LE base64, so no argument quoting can
      // break the script whatever the alert text contains.
      final units = script.codeUnits;
      final bytes = Uint8List(units.length * 2);
      for (var i = 0; i < units.length; i++) {
        bytes[2 * i] = units[i] & 0xff;
        bytes[2 * i + 1] = units[i] >> 8;
      }
      final r = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-EncodedCommand',
        base64Encode(bytes),
      ]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  // MARK: - Escaping helpers

  /// GVariant text-format string literal.
  @visibleForTesting
  static String gvariantString(String s) =>
      "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll('\n', r'\n')}'";

  /// POSIX shell single-quoted literal.
  @visibleForTesting
  static String shellQuote(String s) => "'${s.replaceAll("'", r"'\''")}'";

  static String xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _psString(String s) => "'${s.replaceAll("'", "''")}'";

  static String _appleScriptString(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  static String _systemdQuote(String path) =>
      '"${path.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  static String _systemdSafe(String s) =>
      s.replaceAll(RegExp(r'[\r\n%\\]'), ' ');
}

class _PendingSchedule {
  _PendingSchedule({
    required this.notificationId,
    required this.title,
    required this.body,
    required this.triggerAtUtc,
    this.deepLinkUri,
    this.alertId,
  });

  final int notificationId;
  final String title;
  final String body;
  final DateTime triggerAtUtc;
  final String? deepLinkUri;
  final String? alertId;
  bool ok = false;
}
