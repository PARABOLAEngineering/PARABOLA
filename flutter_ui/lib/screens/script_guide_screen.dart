import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Searchable PARABOLA PowerGlove (`powerglove-v1`) Language Reference & Recipe Catalog,
/// gated behind Developer Options.
class ScriptGuideScreen extends StatefulWidget {
  const ScriptGuideScreen({super.key});

  @override
  State<ScriptGuideScreen> createState() => _ScriptGuideScreenState();
}

class _ScriptGuideScreenState extends State<ScriptGuideScreen> {
  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _guide;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _load() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      setState(() => _guide = ParabolaBridge().getScriptLanguageGuide());
    } catch (_) {}
  }

  bool _matches(String haystack) {
    if (_query.isEmpty) return true;
    return haystack.toLowerCase().contains(_query);
  }

  @override
  Widget build(BuildContext context) {
    if (!AppThemeController.instance.developerOptionsEnabled) {
      return Scaffold(
        appBar: AppBar(title: const Text('PARABOLA PowerGlove Guide')),
        body: const Center(
          child: Text('Enable Developer Options to access the PowerGlove Guide.'),
        ),
      );
    }

    final guide = _guide;
    final sections = (guide?['sections'] as List?)
            ?.whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .where((s) => _matches(
                '${s['title']} ${s['summary']} ${s['body']} ${s['example'] ?? ''}'))
            .toList() ??
        const <Map<String, dynamic>>[];
    final functions = (guide?['functions'] as List?)
            ?.whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .where((f) => _matches(
                '${f['name']} ${f['category']} ${f['signature']} ${f['description']}'))
            .toList() ??
        const <Map<String, dynamic>>[];
    final recipes = (guide?['recipes'] as List?)
            ?.whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .where((r) => _matches(
                '${r['title']} ${r['description']} ${r['script']}'))
            .toList() ??
        const <Map<String, dynamic>>[];

    return Scaffold(
      appBar: AppBar(
        title: Text('${guide?['title'] ?? 'PARABOLA PowerGlove Guide'}'),
        actions: const [LanguageQuickToggleButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (guide != null)
            Text(
              '${guide['tagline']} (${guide['version']})',
              style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
            ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('script_guide_search_field'),
            controller: _searchController,
            decoration: const InputDecoration(
              prefixIcon: Icon(PIcons.search_rounded),
              hintText: 'Search syntax, predicates, or recipes...',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 16),
          Text(
            'Language Overview (${sections.length})',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 8),
          for (final sec in sections)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${sec['title']}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primaryText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('${sec['summary']}',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.text)),
                    const SizedBox(height: 6),
                    Text('${sec['body']}',
                        style:
                            TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                    if ((sec['example'] as String?)?.isNotEmpty == true) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.background.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          '${sec['example']}',
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 11),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'Built-In Predicates & Functions (${functions.length})',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 8),
          for (final fn in functions)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  '${fn['signature']} -> ${fn['returns']}',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${fn['description']}\nExample: ${fn['example']}',
                    style: const TextStyle(fontSize: 11.5)),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'Ready-To-Run Recipes (${recipes.length})',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 8),
          for (final r in recipes)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${r['title']}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, color: AppTheme.text)),
                    const SizedBox(height: 4),
                    Text('${r['description']}',
                        style:
                            TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.background.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        '${r['script']}',
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 11),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        key: Key('guide_load_recipe_${r['id']}'),
                        onPressed: () {
                          final script = r['script'] as String;
                          if (Navigator.canPop(context)) {
                            Navigator.pop(context, script);
                          } else {
                            Navigator.pushNamed(
                              context,
                              '/developer_console',
                              arguments: {
                                'initialTab': 1,
                                'initialScript': script,
                              },
                            );
                          }
                        },
                        icon: const Icon(PIcons.code_rounded, size: 16),
                        label: const Text('Load in PowerGlove Studio'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
