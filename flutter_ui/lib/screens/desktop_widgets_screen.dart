import 'dart:io';

import 'package:flutter/material.dart';

import '../desktop_widget/desktop_widget_host.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/app_feedback.dart';

/// Lists, edits, starts and stops desktop chart widgets (each its own process).
class DesktopWidgetsScreen extends StatefulWidget {
  const DesktopWidgetsScreen({super.key});

  @override
  State<DesktopWidgetsScreen> createState() => _DesktopWidgetsScreenState();
}

const _anchors = ['top_left', 'top_right', 'bottom_left', 'bottom_right', 'center'];
// (refresh, seconds)
const _refreshChoices = <(String, int)>[
  ('live', 60),
  ('interval', 10),
  ('interval', 30),
  ('interval', 60),
  ('interval', 300),
  ('interval', 900),
  ('interval', 3600),
];

class _DesktopWidgetsScreenState extends State<DesktopWidgetsScreen> {
  final ParabolaBridge _bridge = ParabolaBridge();
  List<Map<String, dynamic>> _widgets = const [];
  List<Map<String, dynamic>> _cases = const [];

  AppLocalizations get _l => l10nOf(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    if (!ParabolaBridge.isAvailable) return;
    setState(() {
      _widgets = _bridge.listDesktopChartWidgets();
      _cases = _bridge.listCases();
    });
  }

  String _modeLabel(String mode) => switch (mode) {
        'layer_shell' => _l.lwModeLayerShell,
        'keep_below' => _l.lwModeKeepBelow,
        'keep_below_unpositioned' => _l.lwModeUnpositioned,
        'desktop_level' => _l.lwModeDesktopLevel,
        'tool_window' => _l.lwModeToolWindow,
        _ => _l.lwModeUnknown,
      };

  String _refreshLabel(String refresh, int secs) {
    if (refresh != 'interval') return _l.lwRefreshLive;
    return switch (secs) {
      10 => _l.lwEvery10s,
      30 => _l.lwEvery30s,
      60 => _l.lwEvery1m,
      300 => _l.lwEvery5m,
      900 => _l.lwEvery15m,
      3600 => _l.lwEvery1h,
      _ => '${secs}s',
    };
  }

  String _anchorLabel(String a) => switch (a) {
        'top_left' => _l.lwAnchorTopLeft,
        'bottom_left' => _l.lwAnchorBottomLeft,
        'bottom_right' => _l.lwAnchorBottomRight,
        'center' => _l.lwAnchorCenter,
        _ => _l.lwAnchorTopRight,
      };

  String _supportText() {
    if (Platform.isWindows) return _l.lwSupportWindows;
    if (Platform.isMacOS) return _l.lwSupportMac;
    return switch (DesktopWidgetHost.linuxSupportHint()) {
      'gnome' => _l.lwSupportGnome,
      'x11' => _l.lwSupportX11,
      _ => _l.lwSupportLayerShell,
    };
  }

  Future<void> _start(Map<String, dynamic> w) async {
    try {
      await DesktopWidgetHost.launch(w['id'] as String);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_l.lwStartFailed('$e'))));
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (mounted) setState(() {});
  }

  void _toggleAutostart(Map<String, dynamic> w) {
    final id = w['id'] as String;
    final f = DesktopWidgetHost.autostartFile(id);
    final String msg;
    if (f.existsSync()) {
      f.deleteSync();
      msg = _l.lwAutostartRemoved;
    } else {
      final name = (w['title'] as String?)?.trim();
      msg = _l.lwAutostartWritten(DesktopWidgetHost.writeAutostart(
              id, name == null || name.isEmpty ? _l.lwTitle : name)
          .path);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    setState(() {});
  }

  Future<void> _edit(Map<String, dynamic>? existing) async {
    final cfg = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _DesktopWidgetEditor(
        initial: existing ?? {'title': _l.lwSkyNow},
        cases: _cases,
        anchorLabel: _anchorLabel,
        refreshLabel: _refreshLabel,
      ),
    );
    if (cfg == null) return;
    final saved = _bridge.saveDesktopChartWidget(cfg);
    if (saved != null) {
      final id = saved['id'] as String;
      // Running widgets pick up new settings on restart.
      if (DesktopWidgetHost.runningInfo(id) != null) {
        DesktopWidgetHost.stop(id);
        await DesktopWidgetHost.launch(id);
      }
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(_l.lwTitle),
      ),
      floatingActionButton: DesktopWidgetHost.isDesktop
          ? FloatingActionButton.extended(
              key: const Key('desktop_widgets_add'),
              onPressed: () => _edit(null),
              icon: const Icon(PIcons.add_rounded),
              label: Text(_l.lwAdd),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_l.lwIntro, style: TextStyle(color: AppTheme.text)),
          const SizedBox(height: 8),
          Text(DesktopWidgetHost.isDesktop ? _supportText() : _l.lwDesktopOnly,
              style: TextStyle(color: AppTheme.textMuted)),
          const SizedBox(height: 16),
          if (_widgets.isEmpty)
            Text(_l.lwEmpty, style: TextStyle(color: AppTheme.textMuted)),
          for (final w in _widgets) _tile(w),
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> w) {
    final id = w['id'] as String;
    final running = DesktopWidgetHost.runningInfo(id);
    final caseId = w['caseId'] as String?;
    final caseTitle = caseId == null
        ? _l.lwSkyNow
        : (_cases.firstWhere((c) => c['id'] == caseId,
                orElse: () => {'title': caseId})['title'] ??
            caseId)
            .toString();
    final status = running == null
        ? _l.lwNotRunning
        : _l.lwRunningMode(_modeLabel(running['mode']?.toString() ?? ''));
    final refresh = _refreshLabel(w['refresh']?.toString() ?? 'live',
        (w['refreshSeconds'] as num?)?.toInt() ?? 60);
    final autostart =
        Platform.isLinux && DesktopWidgetHost.autostartFile(id).existsSync();
    return Card(
      color: AppTheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text((w['title'] as String?)?.isNotEmpty == true ? w['title'] : caseTitle,
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
            Text([caseTitle, refresh, status].join(' · '),
                style: TextStyle(color: AppTheme.textMuted)),
            Wrap(
              spacing: 8,
              children: [
                running == null
                    ? TextButton.icon(
                        onPressed: () => _start(w),
                        icon: const Icon(PIcons.play_arrow_rounded),
                        label: Text(_l.lwStart))
                    : TextButton.icon(
                        onPressed: () => setState(() => DesktopWidgetHost.stop(id)),
                        icon: const Icon(PIcons.stop_circle_outlined),
                        label: Text(_l.lwStop)),
                TextButton.icon(
                    onPressed: () => _edit(w),
                    icon: const Icon(PIcons.tune_rounded),
                    label: Text(_l.lwEdit)),
                if (Platform.isLinux)
                  FilterChip(
                    selected: autostart,
                    onSelected: (_) => _toggleAutostart(w),
                    label: Text(_l.lwAutostart),
                  ),
                TextButton.icon(
                    onPressed: () {
                      final name = (w['title'] as String?)?.isNotEmpty == true
                          ? w['title'] as String
                          : caseTitle;
                      final failed = _l.shellUndoFailed;
                      DesktopWidgetHost.stop(id);
                      final f = DesktopWidgetHost.autostartFile(id);
                      final hadAutostart = f.existsSync();
                      if (hadAutostart) f.deleteSync();
                      _bridge.deleteDesktopChartWidget(id);
                      _load();
                      showUndoToast(context, _l.shellRemovedNamed(name), () async {
                        if (_bridge.saveDesktopChartWidget(w) == null) throw StateError(failed);
                        if (hadAutostart) DesktopWidgetHost.writeAutostart(id, name);
                        if (running != null) await DesktopWidgetHost.launch(id);
                        if (mounted) _load();
                      });
                    },
                    icon: const Icon(PIcons.delete_outline_rounded),
                    label: Text(_l.lwDelete)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopWidgetEditor extends StatefulWidget {
  final Map<String, dynamic> initial;
  final List<Map<String, dynamic>> cases;
  final String Function(String) anchorLabel;
  final String Function(String, int) refreshLabel;

  const _DesktopWidgetEditor({
    required this.initial,
    required this.cases,
    required this.anchorLabel,
    required this.refreshLabel,
  });

  @override
  State<_DesktopWidgetEditor> createState() => _DesktopWidgetEditorState();
}

class _DesktopWidgetEditorState extends State<_DesktopWidgetEditor> {
  late final Map<String, dynamic> _c = {
    'transits': true,
    'aspects': true,
    'sizePx': 360,
    'opacity': 1.0,
    'refresh': 'live',
    'refreshSeconds': 60,
    'anchor': 'top_right',
    'marginX': 48,
    'marginY': 48,
    ...widget.initial,
  };
  late final TextEditingController _title =
      TextEditingController(text: _c['title']?.toString() ?? '');

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  int _int(String k) => (_c[k] as num).toInt();

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final caseId = _c['caseId'] as String?;
    final refreshIdx = _refreshChoices.indexWhere((r) =>
        r.$1 == _c['refresh'] &&
        (r.$1 == 'live' || r.$2 == _int('refreshSeconds')));
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(widget.initial['id'] == null ? l.lwAdd : l.lwEdit),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _title,
                decoration: InputDecoration(labelText: l.lwWidgetName),
              ),
              DropdownButtonFormField<String?>(
                initialValue: caseId,
                decoration: InputDecoration(labelText: l.lwChart),
                isExpanded: true,
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(l.lwSkyNow)),
                  for (final c in widget.cases)
                    DropdownMenuItem<String?>(
                        value: c['id'] as String,
                        child: Text((c['title'] ?? c['id']).toString(),
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _c['caseId'] = v;
                  _c['chartId'] = null;
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.lwTransits),
                value: _c['transits'] == true,
                onChanged: caseId == null ? null : (v) => setState(() => _c['transits'] = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.lwAspects),
                value: _c['aspects'] == true,
                onChanged: (v) => setState(() => _c['aspects'] = v),
              ),
              Text(l.lwSize(_int('sizePx'))),
              Slider(
                min: 160,
                max: 1200,
                divisions: 26,
                value: _int('sizePx').clamp(160, 1200).toDouble(),
                label: l.lwSize(_int('sizePx')),
                onChanged: (v) => setState(() => _c['sizePx'] = v.round()),
              ),
              Text(l.lwOpacity(((_c['opacity'] as num) * 100).round())),
              Slider(
                min: 0.2,
                max: 1.0,
                divisions: 16,
                value: (_c['opacity'] as num).toDouble().clamp(0.2, 1.0),
                label: l.lwOpacity(((_c['opacity'] as num) * 100).round()),
                onChanged: (v) => setState(() => _c['opacity'] = v),
              ),
              DropdownButtonFormField<int>(
                initialValue: refreshIdx < 0 ? 0 : refreshIdx,
                decoration: InputDecoration(labelText: l.lwRefresh),
                isExpanded: true,
                items: [
                  for (var i = 0; i < _refreshChoices.length; i++)
                    DropdownMenuItem(
                        value: i,
                        child: Text(widget.refreshLabel(
                            _refreshChoices[i].$1, _refreshChoices[i].$2))),
                ],
                onChanged: (i) => setState(() {
                  _c['refresh'] = _refreshChoices[i ?? 0].$1;
                  _c['refreshSeconds'] = _refreshChoices[i ?? 0].$2;
                }),
              ),
              DropdownButtonFormField<String>(
                initialValue: _c['anchor'] as String,
                decoration: InputDecoration(labelText: l.lwPosition),
                items: [
                  for (final a in _anchors)
                    DropdownMenuItem(value: a, child: Text(widget.anchorLabel(a))),
                ],
                onChanged: (v) => setState(() => _c['anchor'] = v ?? 'top_right'),
              ),
              Text(l.lwMarginX(_int('marginX'))),
              Slider(
                min: 0,
                max: 800,
                divisions: 40,
                value: _int('marginX').clamp(0, 800).toDouble(),
                label: l.lwMarginX(_int('marginX')),
                onChanged: (v) => setState(() => _c['marginX'] = v.round()),
              ),
              Text(l.lwMarginY(_int('marginY'))),
              Slider(
                min: 0,
                max: 800,
                divisions: 40,
                value: _int('marginY').clamp(0, 800).toDouble(),
                label: l.lwMarginY(_int('marginY')),
                onChanged: (v) => setState(() => _c['marginY'] = v.round()),
              ),
              DropdownButtonFormField<int>(
                initialValue: (_c['monitor'] as num?)?.toInt() ?? -1,
                decoration: InputDecoration(labelText: l.lwMonitor),
                items: [
                  DropdownMenuItem(value: -1, child: Text(l.lwMonitorPrimary)),
                  // shortcut: fixed list of 4 screens; enumerate real monitors if users need more.
                  for (var i = 0; i < 4; i++)
                    DropdownMenuItem(value: i, child: Text(l.lwMonitorN(i + 1))),
                ],
                onChanged: (v) => setState(() => _c['monitor'] = (v ?? -1) < 0 ? null : v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.lwCancel)),
        FilledButton(
            key: const Key('desktop_widget_save'),
            onPressed: () =>
                Navigator.of(context).pop({..._c, 'title': _title.text.trim()}),
            child: Text(l.lwSave)),
      ],
    );
  }
}
