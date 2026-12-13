import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';

/// Downloads the pinned MPCORB shards into [stagingDir], resuming parts already
/// fetched at full size. The core verifies every checksum when installing.
Future<void> downloadAsteroidCatalog({
  required String manifestUrl,
  required String stagingDir,
  required void Function(int done, int total) onProgress,
  HttpClient? client,
}) async {
  final http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 20));
  final dir = Directory(stagingDir)..createSync(recursive: true);
  final base = Uri.parse(manifestUrl);
  Future<void> fetch(Uri url, File dest) async {
    final req = await http.getUrl(url);
    final res = await req.close();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode} for ${url.pathSegments.last}', uri: url);
    }
    final tmp = File('${dest.path}.download');
    await res.pipe(tmp.openWrite());
    await tmp.rename(dest.path);
  }

  try {
    final manifestFile = File('${dir.path}/mpcorb.parts.json');
    await fetch(base, manifestFile);
    final m = jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
    final parts = (m['parts'] as List).cast<Map<String, dynamic>>();
    final total = parts.fold<int>(0, (a, p) => a + (p['bytes'] as num).toInt());
    var done = 0;
    onProgress(done, total);
    for (final p in parts) {
      final name = p['name'] as String;
      final size = (p['bytes'] as num).toInt();
      final f = File('${dir.path}/$name');
      if (!(f.existsSync() && f.lengthSync() == size)) {
        await fetch(base.resolve(name), f);
      }
      done += size;
      onProgress(done, total);
    }
  } finally {
    if (client == null) http.close(force: true);
  }
}

/// Settings card for the full asteroid catalogue (every known minor planet).
class AsteroidCatalogCard extends StatefulWidget {
  const AsteroidCatalogCard({super.key});

  @override
  State<AsteroidCatalogCard> createState() => _AsteroidCatalogCardState();
}

class _AsteroidCatalogCardState extends State<AsteroidCatalogCard> {
  Map<String, dynamic>? _status;
  double? _progress;
  String _phase = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    if (ParabolaBridge.isAvailable) _status = ParabolaBridge().getAsteroidCatalogStatus();
  }

  Future<void> _download() async {
    final s = _status;
    if (s == null) return;
    setState(() {
      _error = null;
      _progress = 0;
      _phase = 'Downloading';
    });
    try {
      await downloadAsteroidCatalog(
        manifestUrl: s['manifestUrl'] as String,
        stagingDir: s['stagingDir'] as String,
        onProgress: (d, t) {
          if (mounted) setState(() => _progress = t == 0 ? 0 : d / t);
        },
      );
      if (mounted) setState(() => _phase = 'Verifying and installing');
      final st = await ParabolaBridge().installAsteroidCatalog();
      if (mounted) setState(() => _status = st);
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  String _phaseText(AppLocalizations l) => _phase == 'Downloading' ? l.featAstDownloading : l.featAstVerifying;

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final s = _status;
    final installed = s?['installed'] == true;
    final mb = (((s?['downloadBytes'] as num?) ?? 0) / 1e6).round();
    final count = (s?['objects'] as num?)?.toInt() ?? 0;
    final built = '${s?['buildDate'] ?? ''}';
    final builtText = built.length == 8
        ? l.featAstCompiled('${built.substring(0, 4)}-${built.substring(4, 6)}-${built.substring(6)}')
        : '';
    return Padding(
      key: const Key('asteroid_catalog_card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.featAstTitle,
              style: TextStyle(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            installed
                ? l.featAstInstalled('$count', builtText)
                : l.featAstAbout('$mb'),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          if (_progress != null) ...[
            Semantics(
              label: l.featAstPhaseLabel(_phaseText(l)),
              value: l.featPercent((_progress! * 100).round()),
              child: LinearProgressIndicator(value: _phase == 'Downloading' ? _progress : null),
            ),
            const SizedBox(height: 4),
            Text('${_phaseText(l)}… ${_phase == 'Downloading' ? '${(_progress! * 100).round()}%' : ''}',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
          ] else if (!installed)
            FilledButton.icon(
              key: const Key('asteroid_catalog_download'),
              onPressed: s == null ? null : _download,
              icon: const Icon(Icons.download, size: 18),
              label: Text(l.featAstDownload('$mb')),
            )
          else if (s?['removable'] == true)
            OutlinedButton(
              key: const Key('asteroid_catalog_remove'),
              onPressed: () => setState(() => _status = ParabolaBridge().removeAsteroidCatalog()),
              child: Text(l.featAstRemove),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, style: TextStyle(color: AppTheme.error, fontSize: 11.5)),
            ),
        ],
      ),
    );
  }
}
