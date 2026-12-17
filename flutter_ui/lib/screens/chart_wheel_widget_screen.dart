import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/chart_wheel_widget_sync.dart';
import '../theme.dart';

/// Chooses what the Android / iOS home-screen chart wheel shows (one config for all of them).
class ChartWheelWidgetScreen extends StatefulWidget {
  const ChartWheelWidgetScreen({super.key});

  @override
  State<ChartWheelWidgetScreen> createState() => _ChartWheelWidgetScreenState();
}

class _ChartWheelWidgetScreenState extends State<ChartWheelWidgetScreen> {
  Map<String, dynamic> _cfg = {};
  List<Map<String, dynamic>> _cases = const [];
  Uint8List? _png;
  String _summary = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cfg = await ChartWheelWidgetSync.instance.loadConfig();
    if (!mounted) return;
    setState(() {
      _cfg = cfg;
      if (ParabolaBridge.isAvailable) _cases = ParabolaBridge().listCases();
    });
    _preview();
  }

  void _preview() {
    if (!ParabolaBridge.isAvailable) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    try {
      final f = ParabolaBridge().renderChartWheel({
        ..._cfg,
        'size': 360,
        'theme': dark ? 'cupertino_dark' : 'cupertino_light',
        'lang': Localizations.localeOf(context).languageCode == 'es' ? 'es' : 'en',
      });
      setState(() {
        _png = base64Decode(f['png_base64'] as String);
        _summary = (f['summary'] ?? '').toString();
      });
    } catch (_) {}
  }

  void _set(Map<String, dynamic> changes) {
    setState(() => _cfg = {..._cfg, ...changes});
    _preview();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await ChartWheelWidgetSync.instance.saveConfig(_cfg);
    if (!mounted) return;
    setState(() => _saving = false);
    final l = l10nOf(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? l.wwSaved : l.wwSaveFailed)));
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final caseId = (_cfg['now_sky'] == true) ? null : _cfg['case_id'] as String?;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(backgroundColor: AppTheme.appBarSurface, title: Text(l.wwTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.wwIntro),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            key: ValueKey('ww_chart_$caseId'),
            initialValue: _cases.any((c) => c['id'] == caseId) ? caseId : null,
            decoration: InputDecoration(labelText: l.lwChart),
            isExpanded: true,
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(l.lwSkyNow)),
              for (final c in _cases)
                DropdownMenuItem<String?>(
                  value: c['id'] as String,
                  child: Text((c['title'] ?? c['id']).toString(), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => _set({'case_id': v, 'chart_id': null, 'now_sky': v == null}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.lwTransits),
            value: _cfg['transits'] == true,
            onChanged: caseId == null ? null : (v) => _set({'transits': v}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.lwAspects),
            value: _cfg['aspects'] != false,
            onChanged: (v) => _set({'aspects': v}),
          ),
          const SizedBox(height: 8),
          Text(Platform.isIOS ? l.wwLiveIos : l.wwLiveAndroid),
          const SizedBox(height: 8),
          Text(l.wwPrivacy),
          const SizedBox(height: 16),
          if (_png != null) ...[
            Text(l.wwPreview, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Center(
              child: Semantics(
                image: true,
                label: _summary,
                child: ExcludeSemantics(child: Image.memory(_png!, width: 280, height: 280)),
              ),
            ),
            const SizedBox(height: 16),
          ],
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(l.wwSave),
          ),
        ],
      ),
    );
  }
}
