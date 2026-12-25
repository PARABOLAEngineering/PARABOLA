import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../feature_gates.dart';
import '../theme.dart';
import '../widgets/vault_lock_gate.dart' show VaultSecurityController;
import 'platform_service.dart';
import 'workspace_tab_manager.dart';

/// The chart moment the phone is showing. A chart on the TV moves to it.
typedef StageChart = ({double jd, bool transits, int? selected});

/// The page stack of one navigator, as names and arguments another copy of the
/// app can open. The phone sends its own; the TV compares it with where it is.
class StageRouteObserver extends NavigatorObserver {
  StageRouteObserver([this.onChanged]) {
    current = this;
  }

  /// The observer of the navigator on screen (locking the vault makes a new one).
  static StageRouteObserver? current;

  final VoidCallback? onChanged;
  final List<({Route<dynamic> route, String page})> _pages = [];

  List<String> get pages => [for (final p in _pages) p.page];
  Route<dynamic> routeAt(int i) => _pages[i].route;

  static String encodePage(String name, Object? args) => jsonEncode(
        {'name': name, if (args is Map) 'args': args},
        toEncodable: (_) => null,
      );

  void _add(Route<dynamic>? r, [int? at]) {
    final name = r?.settings.name;
    if (r is! PageRoute || name == null) return;
    String page;
    try {
      page = encodePage(name, r.settings.arguments);
    } catch (_) {
      page = encodePage(name, null); // Arguments that only make sense in this copy.
    }
    _pages.insert(at ?? _pages.length, (route: r, page: page));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _add(route);
    onChanged?.call();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => didRemove(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pages.removeWhere((p) => p.route == route);
    onChanged?.call();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = _pages.indexWhere((p) => p.route == oldRoute);
    if (at >= 0) _pages.removeAt(at);
    _add(newRoute, at >= 0 ? at : null);
    onChanged?.call();
  }
}

/// What the phone tells the TV: the pages open, the chart moment, and a nudge to
/// re-read settings or the vault lock (both copies share one Rust core).
class StageFollow extends ChangeNotifier {
  StageFollow._() {
    if (isCastStage) return;
    AppThemeController.instance.addListener(_settingsChanged);
    VaultSecurityController.instance.addListener(_settingsChanged);
    WorkspaceTabManager.instance.addListener(notifyListeners);
  }
  static final StageFollow instance = StageFollow._();

  int _settings = 0;
  StageChart? _chart;
  String? _pinnedPage;

  void _settingsChanged() {
    _settings++;
    notifyListeners();
  }

  void setChart(StageChart chart) {
    if (chart == _chart) return;
    _chart = chart;
    notifyListeners();
  }

  void routesChanged() {
    _pinnedPage = null;
    _chart = null;
    notifyListeners();
  }

  /// Opens a page on the TV only, until the phone next goes somewhere.
  void openOnStage(String name, Map<String, dynamic> args) {
    _pinnedPage = StageRouteObserver.encodePage(name, args);
    _chart = null;
    notifyListeners();
  }

  Map<String, dynamic> toJson() {
    final tab = AppThemeController.instance.multiTabEnabled ? WorkspaceTabManager.instance.activeTab : null;
    final pages = _pinnedPage != null
        ? [StageRouteObserver.encodePage('/', null), _pinnedPage!]
        : tab != null
            ? [
                StageRouteObserver.encodePage('/', null),
                if (tab.route != '/' && tab.route != '/new_tab') StageRouteObserver.encodePage(tab.route, tab.args),
              ]
            : StageRouteObserver.current?.pages ?? const <String>[];
    final c = _chart;
    return {
      'pages': pages,
      'settings': _settings,
      if (c != null) 'chart': {'jd': c.jd, 'transits': c.transits, 'selected': c.selected},
    };
  }
}

/// Wraps the app on the TV: opens what the phone opens, and turns the phone's
/// trackpad and keyboard into real pointer events and typing.
class CastStageHost extends StatefulWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  const CastStageHost({super.key, required this.navigatorKey, required this.child});

  /// The phone's chart moment, for the chart on the TV to move to.
  static final ValueNotifier<StageChart?> chart = ValueNotifier(null);

  @override
  State<CastStageHost> createState() => _CastStageHostState();
}

class _CastStageHostState extends State<CastStageHost> {
  static const _mouse = 1;
  static const _trackpad = 2;

  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];
  final ValueNotifier<Offset?> _cursor = ValueNotifier(null);
  Timer? _hideCursor;
  Offset _at = Offset.zero;
  bool _added = false;
  bool _pressed = false;
  Offset _pan = Offset.zero;
  List<String> _target = const [];
  int? _settings;

  @override
  void initState() {
    super.initState();
    final platform = ParabolaPlatformService.instance;
    _subs.add(platform.externalStageStream.listen(_follow));
    _subs.add(platform.stageInputStream.listen(_input));
    platform.getInitialExternalStageState().then((m) {
      if (m != null && mounted) _follow(m);
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _hideCursor?.cancel();
    _cursor.dispose();
    super.dispose();
  }

  void _follow(Map<String, dynamic> m) {
    final settings = m['settings'] as int?;
    if (settings != _settings) {
      _settings = settings;
      VaultSecurityController.instance.refreshStatus();
      if (!VaultSecurityController.instance.isLocked) {
        AppThemeController.instance.syncFromRust();
      }
    }
    final pages = [for (final p in (m['pages'] as List?) ?? const []) p as String];
    // Compare with the last request, not with where the TV is: someone may have
    // clicked their way elsewhere on it, and a new minute on the phone's chart
    // is no reason to drag them back.
    if (pages.isNotEmpty && !listEquals(pages, _target)) {
      _target = pages;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPages(pages));
      WidgetsBinding.instance.scheduleFrame();
    }
    final c = m['chart'];
    CastStageHost.chart.value = c is Map
        ? (
            jd: (c['jd'] as num).toDouble(),
            transits: c['transits'] == true,
            selected: c['selected'] as int?,
          )
        : null;
  }

  void _openPages(List<String> pages) {
    final nav = widget.navigatorKey.currentState;
    final here = StageRouteObserver.current;
    if (!mounted || nav == null || here == null || here.pages.isEmpty) return;
    // The dashboard is always at the bottom.
    var same = 1;
    while (same < pages.length && same < here.pages.length && pages[same] == here.pages[same]) {
      same++;
    }
    final keep = here.routeAt(same - 1);
    nav.popUntil((r) => r == keep || r.isFirst);
    for (final page in pages.skip(same)) {
      final m = jsonDecode(page) as Map<String, dynamic>;
      nav.pushNamed(m['name'] as String, arguments: m['args']);
    }
  }

  void _input(Map<String, dynamic> m) {
    double n(String key) => (m[key] as num?)?.toDouble() ?? 0;
    final view = View.of(context);
    switch (m['type']) {
      case 'move':
        final size = view.physicalSize / view.devicePixelRatio;
        if (!_added) {
          _added = true;
          _at = size.center(Offset.zero);
          _send(PointerAddedEvent(viewId: view.viewId, device: _mouse, kind: PointerDeviceKind.mouse, position: _at));
        }
        final next = Offset(
          (_at.dx + n('dx')).clamp(0, size.width - 1),
          (_at.dy + n('dy')).clamp(0, size.height - 1),
        );
        final delta = next - _at;
        _at = next;
        _send(_pressed
            ? PointerMoveEvent(
                viewId: view.viewId, device: _mouse, kind: PointerDeviceKind.mouse,
                position: _at, delta: delta, buttons: kPrimaryMouseButton, pointer: _mouse, timeStamp: _now)
            : PointerHoverEvent(
                viewId: view.viewId, device: _mouse, kind: PointerDeviceKind.mouse,
                position: _at, delta: delta, timeStamp: _now));
        _showCursor();
      case 'down' when !_pressed && _added:
        _pressed = true;
        _send(PointerDownEvent(
            viewId: view.viewId, device: _mouse, kind: PointerDeviceKind.mouse,
            position: _at, buttons: kPrimaryMouseButton, pointer: _mouse, timeStamp: _now));
        _showCursor();
      case 'up' when _pressed:
        _pressed = false;
        _send(PointerUpEvent(
            viewId: view.viewId, device: _mouse, kind: PointerDeviceKind.mouse,
            position: _at, pointer: _mouse, timeStamp: _now));
      case 'panStart':
        _pan = Offset.zero;
        _send(PointerPanZoomStartEvent(
            viewId: view.viewId, device: _trackpad, pointer: _trackpad, position: _at, timeStamp: _now));
      case 'pan':
        final pan = Offset(n('x'), n('y'));
        _send(PointerPanZoomUpdateEvent(
            viewId: view.viewId, device: _trackpad, pointer: _trackpad, position: _at,
            pan: pan, panDelta: pan - _pan, scale: n('scale'), timeStamp: _now));
        _pan = pan;
      case 'panEnd':
        _send(PointerPanZoomEndEvent(
            viewId: view.viewId, device: _trackpad, pointer: _trackpad, position: _at, timeStamp: _now));
      case 'back':
        widget.navigatorKey.currentState?.maybePop();
      case 'text':
        final text = m['text'] as String? ?? '';
        _field?.userUpdateTextEditingValue(
          TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)),
          SelectionChangedCause.keyboard,
        );
      case 'enter':
        final f = _field;
        f?.performAction(f.widget.textInputAction ?? TextInputAction.done);
    }
  }

  static final _clock = Stopwatch()..start();
  Duration get _now => _clock.elapsed;

  void _send(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);

  /// The text field being edited on the TV; selected plain text doesn't count.
  EditableTextState? get _field {
    final f = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    return f == null || f.widget.readOnly ? null : f;
  }

  void _showCursor() {
    _cursor.value = _at;
    _hideCursor?.cancel();
    _hideCursor = Timer(const Duration(seconds: 4), () => _cursor.value = null);
  }

  @override
  Widget build(BuildContext context) => Stack(
        textDirection: TextDirection.ltr,
        children: [
          Positioned.fill(child: widget.child),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(size: Size.infinite, painter: _CursorPainter(_cursor)),
            ),
          ),
        ],
      );
}

class _CursorPainter extends CustomPainter {
  final ValueListenable<Offset?> at;
  _CursorPainter(this.at) : super(repaint: at);

  static final _arrow = Path()
    ..addPolygon(const [
      Offset(0, 0), Offset(0, 22), Offset(5.5, 17), Offset(9, 25), //
      Offset(12.5, 23.5), Offset(9, 15.5), Offset(16, 15.5),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    final p = at.value;
    if (p == null) return;
    canvas.translate(p.dx, p.dy);
    canvas.drawShadow(_arrow, Colors.black, 3, false);
    canvas.drawPath(_arrow, Paint()..color = Colors.white);
    canvas.drawPath(
      _arrow,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black,
    );
  }

  @override
  bool shouldRepaint(_CursorPainter old) => old.at != at;
}
