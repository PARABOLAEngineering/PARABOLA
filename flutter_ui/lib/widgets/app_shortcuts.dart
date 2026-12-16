import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../print/print_sheet.dart';
import '../services/gamepad/gamepad_service.dart';
import '../services/keymap.dart';
import '../services/voice_actions.dart';
import '../theme.dart';
import 'moment_save_bar.dart';

/// Screens that own an app-wide action (the dashboard's tabs, search, Here &
/// Now) register it here while they are mounted.
final appShortcutHandlers = <String, VoidCallback>{};

/// The open chart's actions (built fresh on each call), for the Mac menu bar.
final chartMenuHandlers = ValueNotifier<Map<String, VoidCallback> Function()?>(null);


/// App-wide keyboard shortcuts, above every route.
class AppShortcuts extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  const AppShortcuts({super.key, required this.navigatorKey, required this.child});

  NavigatorState? get _nav => navigatorKey.currentState;
  BuildContext? get _ctx => _nav?.overlay?.context;

  void _push(String route) => _nav?.pushNamed(route);

  void _textScale(double? to, [double by = 0]) {
    final ctrl = AppThemeController.instance;
    final a = ctrl.accessibility;
    ctrl.updateAccessibility(
        a.copyWith(largeTextScale: (to ?? a.largeTextScale + by).clamp(0.85, 2.0)));
  }

  Map<String, VoidCallback> _handlers() {
    final ctrl = AppThemeController.instance;
    return {
      'app.help': () {
        if (_ctx case final c?) showShortcutHelp(c);
      },
      'app.save_moment': () {
        if (_ctx case final c?) showMomentSaveBar(c);
      },
      'app.print': () {
        if (_ctx case final c?) printCurrentScreen(c);
      },
      'app.compatibility': () {
        if (_ctx case final c?) promptCompatibility(c);
      },
      'app.add_person': () {
        if (_ctx case final c?) promptAddPerson(c);
      },
      'app.timeline': () => _push('/timeline'),
      'app.patterns': () => _push('/pattern_search'),
      'app.planetarium': () => _push('/planetarium'),
      'app.appearance': () => _push('/appearance'),
      'app.shortcuts': () => _push('/keyboard_shortcuts'),
      'app.new_case': () => _push('/create_case'),
      'app.text_bigger': () => _textScale(null, 0.05),
      'app.text_smaller': () => _textScale(null, -0.05),
      'app.text_reset': () => _textScale(1.0),
      'app.high_visibility': () {
        final a = ctrl.accessibility;
        ctrl.updateAccessibility(
            a.copyWith(highVisibility: ctrl.highVisibilityActive ? 'off' : 'on'));
      },
      'app.back': () => _nav?.maybePop(),
      // Registered by the screen that owns them (e.g. the dashboard).
      ...appShortcutHandlers,
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: KeymapController.instance,
        builder: (_, _) => Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, e) => KeymapController.instance.handle(e, _handlers()),
          child: Stack(
            textDirection: TextDirection.ltr,
            fit: StackFit.passthrough,
            children: [
              Platform.isMacOS && !_inTest
                  ? _menuBar(RepaintBoundary(key: screenPictureKey, child: child))
                  : RepaintBoundary(key: screenPictureKey, child: child),
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _PadCursor(GamepadService.instance.cursor)),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  static bool get _inTest => Platform.environment.containsKey('FLUTTER_TEST');

  /// The Mac menu bar: every action, with its shortcut, where VoiceOver
  /// (VO-M) and Help search find it.
  Widget _menuBar(Widget child) => ValueListenableBuilder(
        valueListenable: chartMenuHandlers,
        builder: (_, chart, _) {
          final app = _handlers();
          final chartActions = chart?.call() ?? const <String, VoidCallback>{};
          PlatformMenuItem item(KeyAction a, VoidCallback? run) => PlatformMenuItem(
                label: a.label,
                shortcut: _menuShortcut(a.id),
                onSelected: run == null ? null : () => runActionOnce(a.id, run),
              );
          List<PlatformMenuItemGroup> groupsOf(KeyScope scope, Map<String, VoidCallback> run) {
            final byGroup = <String, List<PlatformMenuItem>>{};
            for (final a in kKeyActions.where((a) => a.scope == scope)) {
              if (a.id == 'app.back' || RegExp(r'chart\.body_\d+$').hasMatch(a.id)) continue;
              byGroup.putIfAbsent(a.group, () => []).add(item(a, run[a.id]));
            }
            return [for (final g in byGroup.values) PlatformMenuItemGroup(members: g)];
          }

          return PlatformMenuBar(
            menus: [
              PlatformMenu(label: 'PARABOLA', menus: [
                PlatformMenuItemGroup(members: [
                  if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.about))
                    const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.about),
                ]),
                PlatformMenuItemGroup(members: [
                  item(kKeyActionsById['app.appearance']!, app['app.appearance']),
                  item(kKeyActionsById['app.shortcuts']!, app['app.shortcuts']),
                ]),
                const PlatformMenuItemGroup(members: [
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.servicesSubmenu),
                ]),
                const PlatformMenuItemGroup(members: [
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hideOtherApplications),
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.showAllApplications),
                ]),
                const PlatformMenuItemGroup(members: [
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
                ]),
              ]),
              PlatformMenu(label: 'File', menus: [
                PlatformMenuItemGroup(members: [
                  for (final id in ['app.new_case', 'app.add_person', 'app.save_moment', 'app.here_and_now'])
                    item(kKeyActionsById[id]!, app[id]),
                ]),
                PlatformMenuItemGroup(members: [
                  item(kKeyActionsById['app.compatibility']!, app['app.compatibility']),
                ]),
                PlatformMenuItemGroup(members: [
                  item(kKeyActionsById['app.print']!, app['app.print']),
                ]),
              ]),
              PlatformMenu(label: 'View', menus: [
                PlatformMenuItemGroup(members: [
                  for (final a in kKeyActions.where((a) => a.group == 'View')) item(a, app[a.id]),
                ]),
                const PlatformMenuItemGroup(members: [
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.toggleFullScreen),
                ]),
              ]),
              PlatformMenu(label: 'Go', menus: [
                PlatformMenuItemGroup(members: [
                  for (final a in kKeyActions.where((a) =>
                      a.group == 'Navigate' && a.id != 'app.back' && a.id != 'app.appearance' && a.id != 'app.shortcuts'))
                    item(a, app[a.id]),
                  item(kKeyActionsById['app.search']!, app['app.search']),
                ]),
              ]),
              PlatformMenu(label: 'Chart', menus: groupsOf(KeyScope.chart, chartActions)),
              PlatformMenu(label: 'Window', menus: const [
                PlatformMenuItemGroup(members: [
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.minimizeWindow),
                  PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.zoomWindow),
                ]),
              ]),
              PlatformMenu(label: 'Help', menus: [
                PlatformMenuItemGroup(members: [item(kKeyActionsById['app.help']!, app['app.help'])]),
              ]),
            ],
            child: child,
          );
        },
      );
}

/// The ring a controller user steers by: light on dark, so it shows on any theme.
class _PadCursor extends CustomPainter {
  final ValueListenable<Rect?> at;
  _PadCursor(this.at) : super(repaint: at);

  @override
  void paint(Canvas canvas, Size size) {
    final r = at.value;
    if (r == null) return;
    final ring = RRect.fromRectAndRadius(r.inflate(3), const Radius.circular(12));
    Paint line(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = c;
    canvas
      ..drawRRect(ring, line(const Color(0xFF000000), 6))
      ..drawRRect(ring, line(const Color(0xFFFFFFFF), 3));
  }

  @override
  bool shouldRepaint(_PadCursor old) => old.at != at;
}

/// A menu key equivalent, only for bindings with ⌘, ⌃ or ⌥: plain keys as
/// menu equivalents would fire while typing.
MenuSerializableShortcut? _menuShortcut(String id) {
  for (final raw in KeymapController.instance.bindingsFor(id)) {
    final b = KeyBinding.parse(raw);
    if (b == null || !b.hasCommandModifier) continue;
    if (b.key != null) {
      return SingleActivator(b.key!, control: b.ctrl, alt: b.alt, shift: b.shift, meta: b.meta);
    }
    return CharacterActivator(b.character!, control: b.ctrl, alt: b.alt, meta: b.meta);
  }
  return null;
}

/// Every shortcut, grouped, with a way to change them.
Future<void> showShortcutHelp(BuildContext context) {
  final km = KeymapController.instance;
  // Show the buttons of whatever is in the person's hands.
  final pad = GamepadService.instance.active.value;
  List<String> keysOf(KeyAction a) =>
      [for (final k in km.bindingsFor(a.id)) if (KeyBinding.isPad(k) == pad) k];
  final groups = <String, List<KeyAction>>{};
  for (final a in kKeyActions) {
    if (pad && keysOf(a).isEmpty) continue;
    groups.putIfAbsent('${a.scope == KeyScope.chart ? 'Chart · ' : ''}${a.group}', () => []).add(a);
  }
  Widget row(String label, String keys) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: AppTheme.text))),
          Text(
            keys,
            style: TextStyle(
                color: AppTheme.textMuted, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ]),
      );
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('shortcut_help_dialog'),
      title: Text(pad ? 'Controller' : 'Keyboard shortcuts'),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            if (pad) ...[
              row('Choose', 'A button'),
              row('Back', 'B button'),
              row('Move between controls', 'Left stick'),
              row('Scroll, or look around the sky', 'Right stick'),
              row('Zoom the sky', 'LT and RT buttons'),
              row('Wind the chart, or step its time', 'D-pad'),
            ],
            for (final g in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(g.key.toUpperCase(),
                    style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1)),
              ),
              for (final a in g.value)
                row(a.label, keysOf(a).map(KeyBinding.describe).join('  ·  ')),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            Navigator.pushNamed(context, '/keyboard_shortcuts');
          },
          child: const Text('Change shortcuts'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

Future<String?> _ask(BuildContext context, String title, List<(String label, String hint)> fields) async {
  final ctrls = [for (final _ in fields) TextEditingController()];
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < fields.length; i++)
          TextField(
            key: Key('prompt_field_$i'),
            controller: ctrls[i],
            autofocus: i == 0,
            decoration: InputDecoration(labelText: fields[i].$1, hintText: fields[i].$2),
            onSubmitted: (_) => i == fields.length - 1 ? Navigator.pop(ctx, true) : null,
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
      ],
    ),
  );
  final values = [for (final c in ctrls) c.text.trim()];
  for (final c in ctrls) {
    c.dispose();
  }
  return ok == true && values.first.isNotEmpty ? values.join('\u0000') : null;
}

/// "Compatibility with…": a saved name, or a new person with their details.
Future<void> promptCompatibility(BuildContext context) async {
  final got = await _ask(context, 'Compatibility with…', [
    ('Name', 'Someone you saved, or someone new'),
    ('Their birth details (if new)', 'e.g. 3 March 1991, 7:30 pm, Lagos'),
  ]);
  if (got == null || !context.mounted) return;
  final [name, details] = got.split('\u0000');
  final link = Uri(scheme: 'parabola', host: 'v1', path: '/voice/compat', queryParameters: {
    'with': name,
    if (details.isNotEmpty) 'details': details,
  });
  final said = await VoiceActions.handle(context, link.toString(), speak: false);
  if (context.mounted && !said.contains('out of 100')) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(said)));
  }
}

/// Adds a person from their name and birth details in one line.
Future<void> promptAddPerson(BuildContext context) async {
  final got = await _ask(context, 'Add a person', [
    ('Name', 'e.g. Ana'),
    ('Birth details', 'e.g. 3 March 1991, 7:30 pm, Lagos'),
  ]);
  if (got == null || !context.mounted) return;
  final [name, details] = got.split('\u0000');
  final link = Uri(scheme: 'parabola', host: 'v1', path: '/voice/person', queryParameters: {
    'name': name,
    'details': details,
  });
  final said = await VoiceActions.handle(context, link.toString(), speak: false);
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(said)));
  }
}
