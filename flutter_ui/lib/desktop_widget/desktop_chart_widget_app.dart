import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/chart_wheel_painter.dart';
import '../theme.dart';
import 'desktop_widget_host.dart';

/// Entry for `flutter_ui --parabola-widget[=<id>]`: only the chart wheel, in a
/// borderless transparent window the native runner places on the desktop.
Future<void> runDesktopChartWidget(String id) async {
  final bridge = ParabolaBridge();
  if (ParabolaBridge.isAvailable) AppThemeController.instance.syncFromRust();
  final saved = ParabolaBridge.isAvailable
      ? bridge.listDesktopChartWidgets()
      : const <Map<String, dynamic>>[];
  final cfg = saved.firstWhere((w) => w['id'] == id,
      orElse: () => <String, dynamic>{'id': id.isEmpty ? 'sky_now' : id});
  final wid = cfg['id'] as String;
  final mode = await DesktopWidgetHost.configureWindow(cfg);
  DesktopWidgetHost.markRunning(wid, mode);
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) {
      DesktopWidgetHost.markStopped(wid);
      exit(0);
    });
  }
  void close() {
    DesktopWidgetHost.markStopped(wid);
    exit(0);
  }

  runApp(DesktopChartWidgetApp(
    config: cfg,
    render: bridge.renderChartWheel,
    onClose: close,
    onOpenApp: () =>
        DesktopWidgetHost.openApp(caseId: cfg['caseId'] as String?),
    onOpenSettings: () =>
        DesktopWidgetHost.openApp(route: '/desktop_widgets'),
    onConfigChanged: (c) => bridge.saveDesktopChartWidget(c),
  ));
}

class DesktopChartWidgetApp extends StatelessWidget {
  final Map<String, dynamic> config;
  final Map<String, dynamic> Function(Map<String, dynamic> request) render;
  final VoidCallback? onClose;
  final VoidCallback? onOpenApp;
  final VoidCallback? onOpenSettings;
  final ValueChanged<Map<String, dynamic>>? onConfigChanged;
  final DateTime Function()? clock;

  const DesktopChartWidgetApp({
    super.key,
    required this.config,
    required this.render,
    this.onClose,
    this.onOpenApp,
    this.onOpenSettings,
    this.onConfigChanged,
    this.clock,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      theme: AppTheme.themeData.copyWith(
          scaffoldBackgroundColor: Colors.transparent,
          canvasColor: Colors.transparent),
      locale: AppThemeController.instance.activeLocale,
      supportedLocales: kParabolaSupportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Material(
        type: MaterialType.transparency,
        child: DesktopChartWidgetView(
          config: config,
          render: render,
          onClose: onClose,
          onOpenApp: onOpenApp,
          onOpenSettings: onOpenSettings,
          onConfigChanged: onConfigChanged,
          clock: clock,
        ),
      ),
    );
  }
}

class DesktopChartWidgetView extends StatefulWidget {
  final Map<String, dynamic> config;
  final Map<String, dynamic> Function(Map<String, dynamic> request) render;
  final VoidCallback? onClose;
  final VoidCallback? onOpenApp;
  final VoidCallback? onOpenSettings;
  final ValueChanged<Map<String, dynamic>>? onConfigChanged;
  final DateTime Function()? clock;

  const DesktopChartWidgetView({
    super.key,
    required this.config,
    required this.render,
    this.onClose,
    this.onOpenApp,
    this.onOpenSettings,
    this.onConfigChanged,
    this.clock,
  });

  @override
  State<DesktopChartWidgetView> createState() => DesktopChartWidgetViewState();
}

class DesktopChartWidgetViewState extends State<DesktopChartWidgetView> {
  late Map<String, dynamic> _cfg = Map.of(widget.config);
  Map<String, dynamic>? _frame;
  String? _error;
  Timer? _timer;
  int _lastMinute = -1;

  /// The repaint timer's period (1 s in live mode), for tests.
  @visibleForTesting
  Duration? timerPeriod;

  DateTime _now() => (widget.clock ?? DateTime.now)().toUtc();
  bool get _transits => _cfg['transits'] != false;
  bool get _skyNow => (_cfg['caseId'] as String? ?? '').isEmpty;

  static double jdFor(DateTime utc) =>
      utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
    _schedule();
  }

  @override
  void didUpdateWidget(DesktopChartWidgetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config != widget.config) {
      _cfg = Map.of(widget.config);
      _schedule();
      _refresh();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    final live = _cfg['refresh'] != 'interval';
    final secs = ((_cfg['refreshSeconds'] as num?)?.toInt() ?? 60).clamp(5, 86400);
    timerPeriod = live ? const Duration(seconds: 1) : Duration(seconds: secs);
    _timer = Timer.periodic(timerPeriod!, (_) => live ? _liveTick() : _refresh());
  }

  /// Live mode: repaint when the core says something moved a visible amount,
  /// or the minute changed (the summary carries the time).
  void _liveTick() {
    final now = _now();
    final next = (_frame?['next_change_jd'] as num?)?.toDouble();
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    if ((next != null && jdFor(now) >= next) || minute != _lastMinute) {
      _refresh();
    }
  }

  void _refresh({bool announce = false}) {
    final now = _now();
    _lastMinute = now.millisecondsSinceEpoch ~/ 60000;
    final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    try {
      final f = widget.render({
        if (!_skyNow) 'case_id': _cfg['caseId'],
        if (!_skyNow && _cfg['chartId'] != null) 'chart_id': _cfg['chartId'],
        'now_sky': _skyNow,
        'transits': _transits && !_skyNow,
        'aspects': _cfg['aspects'] != false,
        'jd_ut': jdFor(now),
        'size': (_cfg['sizePx'] as num?)?.toInt() ?? 360,
        'skip_png': true,
        'lang': lang,
      });
      setState(() {
        _frame = f;
        _error = null;
      });
      // Only explicit refreshes speak; ticks never do.
      if (announce) announceForAccessibility(context, f['summary']?.toString() ?? '');
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  void _toggleTransits() {
    _cfg = {..._cfg, 'transits': !_transits};
    widget.onConfigChanged?.call(_cfg);
    _refresh(announce: true);
  }

  Future<void> _openMenu(Offset at) async {
    final l = l10nOf(context);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        PopupMenuItem(value: 'refresh', child: Text(l.lwMenuRefresh)),
        if (!_skyNow)
          PopupMenuItem(
              value: 'transits',
              child: Text(_transits ? l.lwMenuTransitsOff : l.lwMenuTransitsOn)),
        PopupMenuItem(value: 'open', child: Text(l.lwMenuOpen)),
        PopupMenuItem(value: 'settings', child: Text(l.lwMenuSettings)),
        PopupMenuItem(value: 'close', child: Text(l.lwMenuClose)),
      ],
    );
    switch (choice) {
      case 'refresh':
        _refresh(announce: true);
      case 'transits':
        _toggleTransits();
      case 'open':
        widget.onOpenApp?.call();
      case 'settings':
        widget.onOpenSettings?.call();
      case 'close':
        widget.onClose?.call();
    }
  }

  List<Map<String, dynamic>> _maps(String key) =>
      ((_frame?[key] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final opacity = ((_cfg['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0);
    final f = _frame;
    final cusps = ((f?['cusps'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    final hasHouses = cusps.length >= 13;
    final defs = AppThemeController.instance.defaultChartSettings;
    final summary = f?['summary']?.toString() ?? (_error != null ? l.lwError(_error!) : l.lwLoading);

    final Widget wheel = f == null
        ? Center(
            child: Text(_error != null ? l.lwError(_error!) : l.lwLoading,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted)))
        : CustomPaint(
            painter: ChartWheelPainter(
              _maps('planets'),
              cusps,
              aspects: _maps('aspects'),
              outerPlanets: _maps('transit_planets'),
              crossAspects: _maps('cross_aspects'),
              ascOverride: hasHouses ? (f['asc'] as num?)?.toDouble() : 0.0,
              mcOverride: hasHouses ? (f['mc'] as num?)?.toDouble() : 270.0,
              drawInnerPlanetGlyphs: true,
              showAspects: _cfg['aspects'] != false,
              showLots: false,
              showDegreeIndicators: false,
              wheelOrientation: defs.wheelOrientation,
              wheelRotationOffsetDeg: defs.wheelRotationOffsetDeg,
              clockwise: defs.wheelDirection == 'clockwise',
              zodiacRingStyle: defs.zodiacRingStyle,
            ),
            child: const SizedBox.expand(),
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () => _menuAtCenter(),
        const SingleActivator(LogicalKeyboardKey.space): () => _menuAtCenter(),
        const SingleActivator(LogicalKeyboardKey.contextMenu): () => _menuAtCenter(),
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): () => _menuAtCenter(),
        const SingleActivator(LogicalKeyboardKey.keyR): () => _refresh(announce: true),
        const SingleActivator(LogicalKeyboardKey.f5): () => _refresh(announce: true),
        const SingleActivator(LogicalKeyboardKey.keyT): () {
          if (!_skyNow) _toggleTransits();
        },
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          key: const Key('desktop_chart_widget_wheel'),
          container: true,
          image: true,
          label: summary,
          hint: l.lwWheelHint,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapDown: (d) => _openMenu(d.globalPosition),
            onLongPressStart: (d) => _openMenu(d.globalPosition),
            child: Opacity(opacity: opacity, child: wheel),
          ),
        ),
      ),
    );
  }

  void _menuAtCenter() {
    final box = context.findRenderObject() as RenderBox?;
    final size = box?.size ?? const Size(200, 200);
    _openMenu(box?.localToGlobal(size.center(Offset.zero)) ?? Offset.zero);
  }
}
