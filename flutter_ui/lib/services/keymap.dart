import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../ffi_bridge.dart';

/// Where a shortcut works: everywhere, or while a chart is open.
enum KeyScope { app, chart }

/// A rebindable action. Bindings are strings such as `mod+shift+s`; `mod` is
/// Cmd on Apple platforms and Ctrl elsewhere.
class KeyAction {
  final String id;
  final String label;
  final String group;
  final KeyScope scope;
  final List<String> defaults;
  const KeyAction(this.id, this.label, this.group, this.scope, this.defaults);
}

const kKeyActions = <KeyAction>[
  // App-wide
  KeyAction('app.help', 'Show keyboard shortcuts', 'General', KeyScope.app, ['?', 'f1', 'padselect']),
  KeyAction('app.here_and_now', 'Here & Now: chart this moment', 'General', KeyScope.app, ['mod+shift+n', 'padstart']),
  KeyAction('app.save_moment', 'Save this moment', 'General', KeyScope.app, ['mod+shift+s']),
  KeyAction('app.compatibility', 'Check compatibility with…', 'Connections', KeyScope.app, ['mod+shift+c']),
  KeyAction('app.add_person', 'Add a person from birth details', 'Connections', KeyScope.app, ['mod+shift+p']),
  KeyAction('app.print', 'Print this screen', 'General', KeyScope.app, ['mod+p']),
  KeyAction('app.new_case', 'New case', 'General', KeyScope.app, ['mod+n']),
  KeyAction('app.search', 'Search cases', 'General', KeyScope.app, ['mod+f', '/']),
  KeyAction('app.tab_now', 'Go to Now', 'Navigate', KeyScope.app, ['alt+0']),
  KeyAction('app.tab_cases', 'Go to Cases', 'Navigate', KeyScope.app, ['alt+1']),
  KeyAction('app.tab_knowledge', 'Go to Knowledge', 'Navigate', KeyScope.app, ['alt+2']),
  KeyAction('app.tab_tools', 'Go to Tools', 'Navigate', KeyScope.app, ['alt+3']),
  KeyAction('app.tab_settings', 'Go to Settings', 'Navigate', KeyScope.app, ['alt+4']),
  KeyAction('app.tab_prev', 'Go to the previous tab', 'Navigate', KeyScope.app, ['alt+pageup', 'padlb']),
  KeyAction('app.tab_next', 'Go to the next tab', 'Navigate', KeyScope.app, ['alt+pagedown', 'padrb']),
  KeyAction('app.timeline', 'Open the timeline', 'Navigate', KeyScope.app, ['mod+t']),
  KeyAction('app.patterns', 'Aspect & pattern search', 'Navigate', KeyScope.app, ['mod+shift+f']),
  KeyAction('app.planetarium', 'Open the planetarium', 'Navigate', KeyScope.app, ['mod+shift+l']),
  KeyAction('app.appearance', 'Themes & accessibility', 'Navigate', KeyScope.app, ['mod+comma']),
  KeyAction('app.shortcuts', 'Edit keyboard shortcuts', 'Navigate', KeyScope.app, ['mod+shift+k']),
  KeyAction('app.text_bigger', 'Bigger text', 'View', KeyScope.app, ['mod+equal', 'mod+shift+equal']),
  KeyAction('app.text_smaller', 'Smaller text', 'View', KeyScope.app, ['mod+minus']),
  KeyAction('app.text_reset', 'Reset text size', 'View', KeyScope.app, ['mod+0']),
  KeyAction('app.high_visibility', 'Toggle high visibility', 'View', KeyScope.app, ['mod+alt+h']),
  KeyAction('app.back', 'Back / close', 'Navigate', KeyScope.app, ['escape']),
  // Chart
  KeyAction('chart.next_body', 'Select next body', 'Select', KeyScope.chart, [']', 'j', 'padrb']),
  KeyAction('chart.prev_body', 'Select previous body', 'Select', KeyScope.chart, ['[', 'k', 'padlb']),
  KeyAction('chart.body_1', 'Select body 1 (Sun)', 'Select', KeyScope.chart, ['1']),
  KeyAction('chart.body_2', 'Select body 2 (Moon)', 'Select', KeyScope.chart, ['2']),
  KeyAction('chart.body_3', 'Select body 3', 'Select', KeyScope.chart, ['3']),
  KeyAction('chart.body_4', 'Select body 4', 'Select', KeyScope.chart, ['4']),
  KeyAction('chart.body_5', 'Select body 5', 'Select', KeyScope.chart, ['5']),
  KeyAction('chart.body_6', 'Select body 6', 'Select', KeyScope.chart, ['6']),
  KeyAction('chart.body_7', 'Select body 7', 'Select', KeyScope.chart, ['7']),
  KeyAction('chart.body_8', 'Select body 8', 'Select', KeyScope.chart, ['8']),
  KeyAction('chart.body_9', 'Select body 9', 'Select', KeyScope.chart, ['9']),
  KeyAction('chart.body_10', 'Select body 10', 'Select', KeyScope.chart, ['0']),
  KeyAction('chart.deselect', 'Deselect body', 'Select', KeyScope.chart, ['escape']),
  KeyAction('chart.body_info', 'Open the selected body\'s card', 'Select', KeyScope.chart, ['enter', 'i']),
  KeyAction('chart.wind_forward', 'Wind selected body forward 1°', 'Wind', KeyScope.chart, ['arrowright', 'l']),
  KeyAction('chart.wind_back', 'Wind selected body back 1°', 'Wind', KeyScope.chart, ['arrowleft', 'h']),
  KeyAction('chart.wind_forward_big', 'Wind selected body forward 10°', 'Wind', KeyScope.chart, ['shift+arrowright', 'shift+l']),
  KeyAction('chart.wind_back_big', 'Wind selected body back 10°', 'Wind', KeyScope.chart, ['shift+arrowleft', 'shift+h']),
  KeyAction('chart.wind_forward_fine', 'Wind selected body forward 0.1°', 'Wind', KeyScope.chart, ['alt+arrowright']),
  KeyAction('chart.wind_back_fine', 'Wind selected body back 0.1°', 'Wind', KeyScope.chart, ['alt+arrowleft']),
  KeyAction('chart.wind_forward_sign', 'Wind selected body to the next sign', 'Wind', KeyScope.chart, ['mod+arrowright']),
  KeyAction('chart.wind_back_sign', 'Wind selected body to the previous sign', 'Wind', KeyScope.chart, ['mod+arrowleft']),
  KeyAction('chart.step_forward', 'Step time forward', 'Time', KeyScope.chart, ['arrowup', 'period']),
  KeyAction('chart.step_back', 'Step time back', 'Time', KeyScope.chart, ['arrowdown', 'comma']),
  KeyAction('chart.step_forward_big', 'Step time forward ×10', 'Time', KeyScope.chart, ['pageup', 'shift+arrowup', 'padrt']),
  KeyAction('chart.step_back_big', 'Step time back ×10', 'Time', KeyScope.chart, ['pagedown', 'shift+arrowdown', 'padlt']),
  KeyAction('chart.now', 'Jump to now', 'Time', KeyScope.chart, ['n', 'home', 'pady']),
  KeyAction('chart.toggle_aspects', 'Toggle aspects', 'Show', KeyScope.chart, ['a', 'padx']),
  KeyAction('chart.toggle_lots', 'Toggle lots', 'Show', KeyScope.chart, ['p']),
  KeyAction('chart.toggle_asteroids', 'Toggle asteroids', 'Show', KeyScope.chart, ['shift+a']),
  KeyAction('chart.toggle_stars', 'Toggle fixed stars', 'Show', KeyScope.chart, ['shift+s']),
  KeyAction('chart.toggle_midpoints', 'Toggle midpoints', 'Show', KeyScope.chart, ['m']),
  KeyAction('chart.read_aloud', 'Read the chart aloud', 'Show', KeyScope.chart, ['r']),
];

final kKeyActionsById = {for (final a in kKeyActions) a.id: a};

bool get _apple =>
    defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;

/// Controller buttons, named by Xbox's labels. A and B are fixed (activate and
/// back), so they are not here to rebind.
const _pad = <String, LogicalKeyboardKey>{
  'padx': LogicalKeyboardKey.gameButtonX,
  'pady': LogicalKeyboardKey.gameButtonY,
  'padlb': LogicalKeyboardKey.gameButtonLeft1,
  'padrb': LogicalKeyboardKey.gameButtonRight1,
  'padlt': LogicalKeyboardKey.gameButtonLeft2,
  'padrt': LogicalKeyboardKey.gameButtonRight2,
  'padstart': LogicalKeyboardKey.gameButtonStart,
  'padselect': LogicalKeyboardKey.gameButtonSelect,
};

const _named = <String, LogicalKeyboardKey>{
  ..._pad,
  'arrowleft': LogicalKeyboardKey.arrowLeft,
  'arrowright': LogicalKeyboardKey.arrowRight,
  'arrowup': LogicalKeyboardKey.arrowUp,
  'arrowdown': LogicalKeyboardKey.arrowDown,
  'left': LogicalKeyboardKey.arrowLeft,
  'right': LogicalKeyboardKey.arrowRight,
  'up': LogicalKeyboardKey.arrowUp,
  'down': LogicalKeyboardKey.arrowDown,
  'enter': LogicalKeyboardKey.enter,
  'return': LogicalKeyboardKey.enter,
  'escape': LogicalKeyboardKey.escape,
  'esc': LogicalKeyboardKey.escape,
  'space': LogicalKeyboardKey.space,
  'tab': LogicalKeyboardKey.tab,
  'backspace': LogicalKeyboardKey.backspace,
  'delete': LogicalKeyboardKey.delete,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pageup': LogicalKeyboardKey.pageUp,
  'pagedown': LogicalKeyboardKey.pageDown,
  'comma': LogicalKeyboardKey.comma,
  'period': LogicalKeyboardKey.period,
  'slash': LogicalKeyboardKey.slash,
  'minus': LogicalKeyboardKey.minus,
  'equal': LogicalKeyboardKey.equal,
  'bracketleft': LogicalKeyboardKey.bracketLeft,
  'bracketright': LogicalKeyboardKey.bracketRight,
  'semicolon': LogicalKeyboardKey.semicolon,
  'quote': LogicalKeyboardKey.quote,
  'backquote': LogicalKeyboardKey.backquote,
};

/// A parsed binding.
class KeyBinding {
  final bool ctrl, alt, shift, meta;
  /// A named key (arrows, letters, digits, F-keys…), or null for [character].
  final LogicalKeyboardKey? key;
  /// A typed character such as `?` or `[`, matched whatever produces it.
  final String? character;
  const KeyBinding({this.ctrl = false, this.alt = false, this.shift = false, this.meta = false, this.key, this.character});

  bool get hasCommandModifier => ctrl || alt || meta;

  static final padKeys = {
    ..._pad.values,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.gameButtonB,
  };
  static bool isPad(String raw) => _pad.containsKey(raw);

  static KeyBinding? parse(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return null;
    final String head;
    final String k;
    if (s == '+') {
      head = '';
      k = '+';
    } else if (s.endsWith('++')) {
      head = s.substring(0, s.length - 2);
      k = '+';
    } else {
      final i = s.lastIndexOf('+');
      head = i < 0 ? '' : s.substring(0, i);
      k = i < 0 ? s : s.substring(i + 1);
    }
    var ctrl = false, alt = false, shift = false, meta = false;
    for (final m in head.split('+').where((m) => m.isNotEmpty)) {
      switch (m) {
        case 'mod':
          if (_apple) {
            meta = true;
          } else {
            ctrl = true;
          }
        case 'ctrl' || 'control':
          ctrl = true;
        case 'alt' || 'option' || 'opt':
          alt = true;
        case 'shift':
          shift = true;
        case 'meta' || 'cmd' || 'command' || 'super' || 'win':
          meta = true;
        default:
          return null;
      }
    }
    LogicalKeyboardKey? key = _named[k];
    if (key == null && RegExp(r'^[a-z0-9]$').hasMatch(k)) {
      key = LogicalKeyboardKey(k.codeUnitAt(0));
    }
    if (key == null && RegExp(r'^f([1-9]|1[0-2])$').hasMatch(k)) {
      key = [
        LogicalKeyboardKey.f1, LogicalKeyboardKey.f2, LogicalKeyboardKey.f3, LogicalKeyboardKey.f4,
        LogicalKeyboardKey.f5, LogicalKeyboardKey.f6, LogicalKeyboardKey.f7, LogicalKeyboardKey.f8,
        LogicalKeyboardKey.f9, LogicalKeyboardKey.f10, LogicalKeyboardKey.f11, LogicalKeyboardKey.f12,
      ][int.parse(k.substring(1)) - 1];
    }
    if (key != null) {
      return KeyBinding(ctrl: ctrl, alt: alt, shift: shift, meta: meta, key: key);
    }
    // Any other single character: match what was typed (e.g. "?", "[").
    if (k.runes.length == 1) {
      return KeyBinding(ctrl: ctrl, alt: alt, meta: meta, character: k);
    }
    return null;
  }

  bool accepts(KeyEvent e, HardwareKeyboard hw) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
    if (hw.isControlPressed != ctrl || hw.isAltPressed != alt || hw.isMetaPressed != meta) {
      return false;
    }
    if (character != null) return e.character == character;
    return hw.isShiftPressed == shift && e.logicalKey == key;
  }

  /// The binding as a person reads it, e.g. "⌘⇧S" or "Ctrl+Shift+S".
  static String describe(String raw) {
    final parts = raw.trim().split('+');
    final out = <String>[];
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i].toLowerCase();
      final last = i == parts.length - 1;
      out.add(switch (p) {
        'mod' => _apple ? '⌘' : 'Ctrl',
        'ctrl' => _apple ? '⌃' : 'Ctrl',
        'alt' => _apple ? '⌥' : 'Alt',
        'shift' => _apple ? '⇧' : 'Shift',
        'meta' => _apple ? '⌘' : 'Win',
        'arrowleft' || 'left' => '←',
        'arrowright' || 'right' => '→',
        'arrowup' || 'up' => '↑',
        'arrowdown' || 'down' => '↓',
        'escape' || 'esc' => 'Esc',
        'comma' => ',',
        'period' => '.',
        'padstart' => 'Menu button',
        'padselect' => 'View button',
        _ when isPad(p) => '${p.substring(3).toUpperCase()} button',
        'minus' => '−',
        'equal' => '=',
        'pageup' => 'PgUp',
        'pagedown' => 'PgDn',
        _ when last && p.length == 1 => p.toUpperCase(),
        _ => p[0].toUpperCase() + p.substring(1),
      });
    }
    return out.join(_apple ? '' : '+');
  }

  /// A binding string from a key press, for recording new shortcuts.
  static String? fromEvent(KeyEvent e, HardwareKeyboard hw) {
    final k = e.logicalKey;
    if ({
      LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight, LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight,
      LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight,
    }.contains(k)) {
      return null;
    }
    String? name = _named.entries.where((x) => x.value == k).map((x) => x.key).firstOrNull;
    final label = k.keyLabel.toLowerCase();
    name ??= RegExp(r'^([a-z0-9]|f([1-9]|1[0-2]))$').hasMatch(label) ? label : null;
    final shift = hw.isShiftPressed;
    if (name == null) {
      final c = e.character;
      if (c == null || c.trim().isEmpty) return null;
      name = c; // e.g. "?" already includes Shift
    }
    final mods = [
      if (hw.isControlPressed) 'ctrl',
      if (hw.isAltPressed) 'alt',
      if (shift && _named.containsKey(name) | RegExp(r'^[a-z0-9]$|^f\d').hasMatch(name)) 'shift',
      if (hw.isMetaPressed) 'meta',
    ];
    return [...mods, name].join('+');
  }
}

/// The user's shortcuts: defaults with their overrides, stored in the vault
/// through the core (GetKeymap / SetKeymap), so scripts can rebind too.
class KeymapController extends ChangeNotifier {
  KeymapController._();
  static final instance = KeymapController._();

  Map<String, List<String>> _overrides = {};
  bool _loaded = false;

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final res = ParabolaBridge().dispatchIntent({'GetKeymap': null});
      _overrides = _parse(res);
    } catch (_) {}
  }

  static Map<String, List<String>> _parse(dynamic res) {
    final keymap = res is Map ? res['Keymap'] : null;
    final b = keymap is Map ? keymap['bindings'] : null;
    if (b is! Map) return {};
    return {for (final e in b.entries) '${e.key}': [for (final k in (e.value as List)) '$k']};
  }

  List<String> bindingsFor(String id) {
    _ensureLoaded();
    return _overrides[id] ?? kKeyActionsById[id]?.defaults ?? const [];
  }

  bool isCustomised(String id) {
    _ensureLoaded();
    return _overrides.containsKey(id);
  }

  /// Every action with its bindings.
  Map<String, List<String>> get effective => {for (final a in kKeyActions) a.id: bindingsFor(a.id)};

  String? _store(Map<String, List<String>> bindings, {required bool merge}) {
    final res = ParabolaBridge().dispatchIntent({
      'SetKeymap': {'bindings': bindings, 'merge': merge},
    });
    if (res is Map && res['Error'] is Map) return res['Error']['reason'] as String?;
    _overrides = _parse(res);
    _loaded = true;
    notifyListeners();
    return null;
  }

  /// Sets [id]'s bindings; returns an error message or null.
  String? setBindings(String id, List<String> keys) => _store({id: keys}, merge: true);

  String? resetAction(String id) {
    _ensureLoaded();
    final next = Map<String, List<String>>.from(_overrides)..remove(id);
    return _store(next, merge: false);
  }

  String? resetAll() => _store({}, merge: false);

  /// Other actions in the same scope (app actions apply everywhere) that
  /// already use [binding].
  List<KeyAction> conflicts(String id, String binding) {
    final scope = kKeyActionsById[id]?.scope;
    final b = binding.trim().toLowerCase();
    return [
      for (final a in kKeyActions)
        if (a.id != id &&
            (a.scope == scope || a.scope == KeyScope.app || scope == KeyScope.app) &&
            bindingsFor(a.id).any((x) => x.toLowerCase() == b))
          a
    ];
  }

  /// The whole key map as a shareable document.
  String exportJson() => const JsonEncoder.withIndent('  ').convert({
        'format': 'parabola-keymap-v1',
        'bindings': effective,
      });

  /// Loads a document from [exportJson]; returns an error message or null.
  String? importJson(String raw) {
    final Object? doc;
    try {
      doc = jsonDecode(raw);
    } catch (_) {
      return 'That is not a PARABOLA keymap file.';
    }
    if (doc is! Map || doc['format'] != 'parabola-keymap-v1' || doc['bindings'] is! Map) {
      return 'That is not a PARABOLA keymap file.';
    }
    final bindings = <String, List<String>>{};
    for (final e in (doc['bindings'] as Map).entries) {
      if (!kKeyActionsById.containsKey(e.key)) continue; // from a newer version
      if (e.value is! List) return 'The keys for ${e.key} are not a list.';
      bindings['${e.key}'] = [for (final k in e.value as List) '$k'];
    }
    return _store(bindings, merge: false);
  }

  /// Runs the first action in [handlers] whose binding matches [event].
  /// Plain keys (no Ctrl, Alt or Cmd) are left alone while typing.
  KeyEventResult handle(KeyEvent event, Map<String, VoidCallback> handlers) {
    final hw = HardwareKeyboard.instance;
    final typing = isTyping;
    for (final entry in handlers.entries) {
      for (final raw in bindingsFor(entry.key)) {
        final b = KeyBinding.parse(raw);
        if (b == null || !b.accepts(event, hw)) continue;
        if (typing && !b.hasCommandModifier && !KeyBinding.isPad(raw)) continue;
        // Holding a key repeats it (continuous winding); never throttle that.
        event is KeyRepeatEvent ? entry.value() : runActionOnce(entry.key, entry.value);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  static bool get isTyping {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}

String? _lastFired;
DateTime _lastFiredAt = DateTime(0);

/// Runs [run] unless [id] just ran: a Cmd shortcut can reach both the Mac
/// menu bar and the key handler.
void runActionOnce(String id, VoidCallback run) {
  final now = DateTime.now();
  if (id == _lastFired && now.difference(_lastFiredAt) < const Duration(milliseconds: 80)) return;
  _lastFired = id;
  _lastFiredAt = now;
  run();
}

/// Runs [handlers] (action id -> callback) when their keys are pressed
/// anywhere inside [child].
class KeymapScope extends StatelessWidget {
  final Map<String, VoidCallback> handlers;
  final Widget child;
  final bool autofocus;
  const KeymapScope({super.key, required this.handlers, required this.child, this.autofocus = false});

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: autofocus,
        canRequestFocus: autofocus,
        skipTraversal: true,
        onKeyEvent: (_, e) => KeymapController.instance.handle(e, handlers),
        child: child,
      );
}
