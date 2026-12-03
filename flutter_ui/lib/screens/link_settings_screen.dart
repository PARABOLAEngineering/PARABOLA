import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';

/// PARABOLA Link: the local API for scripts, apps and web pages on this device.
class LinkSettingsScreen extends StatefulWidget {
  const LinkSettingsScreen({super.key});

  @override
  State<LinkSettingsScreen> createState() => _LinkSettingsScreenState();
}

class _LinkSettingsScreenState extends State<LinkSettingsScreen> {
  Map<String, dynamic> _s = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _run('status');
  }

  Map<String, dynamic>? _run(String action, [Map<String, dynamic> args = const {}]) {
    if (!ParabolaBridge.isAvailable) {
      setState(() => _error = 'PARABOLA native core unavailable.');
      return null;
    }
    final res = ParabolaBridge().dispatchIntent({
      'Link': {'action': action, 'args': args},
    });
    final data = _data(res);
    final err = res is Map && res['Error'] is Map ? res['Error']['reason'] as String? : null;
    final fresh = action == 'status' ? data : _statusData();
    setState(() {
      _error = err;
      if (fresh is Map) _s = fresh.cast<String, dynamic>();
    });
    return data is Map ? data.cast<String, dynamic>() : null;
  }

  dynamic _statusData() {
    final res = ParabolaBridge().dispatchIntent({
      'Link': {'action': 'status', 'args': {}},
    });
    return _data(res);
  }

  static dynamic _data(dynamic res) {
    if (res is! Map) return null;
    final r = res['LinkResult'];
    return r is Map ? r['data'] : null;
  }

  List<Map<String, dynamic>> _list(String k) =>
      [for (final e in (_s[k] as List? ?? const [])) (e as Map).cast<String, dynamic>()];

  int get _port => (_s['config']?['port'] as num?)?.toInt() ?? 47123;
  bool get _enabled => _s['config']?['enabled'] == true;

  Future<void> _newToken() async {
    final name = TextEditingController();
    final chosen = <String>{'read'};
    final scopes = _list('scopes');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('New access token'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                key: const Key('link_token_name'),
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Bitcoin script'),
              ),
              const SizedBox(height: 8),
              for (final sc in scopes)
                CheckboxListTile(
                  key: Key('link_scope_${sc['id']}'),
                  value: chosen.contains(sc['id']),
                  title: Text(sc['id'] as String),
                  subtitle: Text(sc['description'] as String),
                  onChanged: (v) => set(() => v == true ? chosen.add(sc['id'] as String) : chosen.remove(sc['id'])),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              key: const Key('link_token_create'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final res = _run('createToken', {'name': name.text, 'scopes': chosen.toList()});
    final secret = res?['secret'] as String?;
    if (secret == null || !mounted) return;
    unawaited(Clipboard.setData(ClipboardData(text: secret)));
    announceForAccessibility(context, 'Token created and copied. It will not be shown again.');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Copy your token now'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('It is on your clipboard. PARABOLA keeps only a fingerprint of it, so it cannot show it again.'),
          const SizedBox(height: 12),
          SelectableText(secret, key: const Key('link_token_secret'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
      ),
    );
  }

  String get _example => 'curl -s -H "Authorization: Bearer \$PARABOLA_TOKEN" \\\n'
      '  -d \'[["2024-03-05T00:00:00Z", 68000]]\' \\\n'
      '  http://127.0.0.1:$_port/v1/series/btc';

  @override
  Widget build(BuildContext context) {
    final tokens = _list('tokens');
    final rules = _list('rules');
    final series = _list('series');
    final alerts = _list('alerts');
    return Scaffold(
      key: const Key('link_settings_screen'),
      appBar: AppBar(title: const Text('PARABOLA Link')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: AppTheme.error))),
          ),
        IosGroupedCard(header: 'LOCAL API', children: [
          IosGroupedRow(
            key: const Key('link_enabled_row'),
            icon: PIcons.link_rounded,
            iconBgColor: AppTheme.secondary,
            title: 'Let scripts and apps on this device connect',
            subtitle: _enabled
                ? 'On at http://127.0.0.1:$_port. Nothing outside this device can reach it.'
                : 'Off. PARABOLA never connects out; scripts you run send data in.',
            trailing: Switch.adaptive(
              key: const Key('link_enabled_switch'),
              value: _enabled,
              onChanged: (v) => _run('configure', {'enabled': v}),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        IosGroupedCard(header: 'ACCESS TOKENS', children: [
          for (final t in tokens)
            IosGroupedRow(
              icon: PIcons.key_rounded,
              iconBgColor: const Color(0xFF636366),
              title: t['name'] as String,
              subtitle: 'Can: ${(t['scopes'] as List).join(', ')}',
              trailing: IconButton(
                tooltip: 'Revoke ${t['name']}',
                icon: const Icon(PIcons.delete_outline_rounded),
                onPressed: () {
                  _run('revokeToken', {'id': t['id']});
                  announceForAccessibility(context, 'Revoked ${t['name']}.');
                },
              ),
            ),
          IosGroupedRow(
            key: const Key('link_new_token'),
            icon: PIcons.add_rounded,
            iconBgColor: AppTheme.secondary,
            title: 'New token',
            subtitle: 'One per script or app, with only what it needs',
            onTap: _newToken,
          ),
        ]),
        if (rules.isNotEmpty) ...[
          const SizedBox(height: 16),
          IosGroupedCard(header: 'RULES', children: [
            for (final r in rules)
              IosGroupedRow(
                icon: PIcons.show_chart_rounded,
                iconBgColor: const Color(0xFF5856D6),
                title: r['name'] as String,
                subtitle: [r['series'], (r['condition'] as Map?)?['kind']].whereType<String>().join(' · '),
                trailing: IconButton(
                  tooltip: 'Delete rule ${r['name']}',
                  icon: const Icon(PIcons.delete_outline_rounded),
                  onPressed: () => _run('deleteRule', {'id': r['id']}),
                ),
              ),
          ]),
        ],
        if (series.isNotEmpty) ...[
          const SizedBox(height: 16),
          IosGroupedCard(header: 'DATA FROM SCRIPTS', children: [
            for (final s in series)
              IosGroupedRow(
                icon: PIcons.show_chart_rounded,
                iconBgColor: const Color(0xFF34C759),
                title: s['name'] as String,
                subtitle: '${s['count']} points',
                trailing: IconButton(
                  tooltip: 'Delete ${s['name']}',
                  icon: const Icon(PIcons.delete_outline_rounded),
                  onPressed: () => _run('deleteSeries', {'name': s['name']}),
                ),
              ),
          ]),
        ],
        if (alerts.isNotEmpty) ...[
          const SizedBox(height: 16),
          IosGroupedCard(header: 'RECENT ALERTS', children: [
            for (final a in alerts.take(10))
              IosGroupedRow(
                icon: PIcons.show_chart_rounded,
                iconBgColor: const Color(0xFFFF9500),
                title: a['title'] as String,
                subtitle: a['body'] as String,
              ),
          ]),
        ],
        const SizedBox(height: 16),
        Semantics(header: true, child: Text('Try it', style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700))),
        const SizedBox(height: 6),
        SelectableText(_example, style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppTheme.textMuted)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(PIcons.copy_rounded, size: 18),
            label: const Text('Copy example'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _example));
              if (context.mounted) announceForAccessibility(context, 'Example copied.');
            },
          ),
        ),
        Text(
          'Full reference: docs/LINK_API.md. A Bitcoin example that relates prices to transits to its '
          'genesis chart is in examples/link/.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
      ]),
    );
  }
}
