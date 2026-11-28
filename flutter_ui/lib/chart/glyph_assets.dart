import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'glyph_style.dart';

/// Decoded, paint-ready artwork for one glyph override.
class GlyphArtwork {
  final ui.Image? image;
  final ui.Picture? picture;
  final ui.Size size;
  final bool failed;

  const GlyphArtwork({
    this.image,
    this.picture,
    this.size = ui.Size.zero,
    this.failed = false,
  });

  bool get isReady => image != null || picture != null;
}

/// Lazily decodes bundled and Vault glyph artwork once, and exposes it to
/// synchronous painters. Loading is cheap (small images) and repaint is
/// driven through [revision] so a chart never blocks on a glyph decode.
class GlyphAssetCache {
  GlyphAssetCache._();

  static final GlyphAssetCache instance = GlyphAssetCache._();

  static const _bundledColoredPrefix = 'assets/glyphs/icons8_';

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final Map<String, GlyphArtwork> _cache = {};
  final Set<String> _inFlight = {};

  bool isBundledColored(String path) =>
      path.startsWith(_bundledColoredPrefix);

  GlyphArtwork? lookup(String path) => _cache[path];

  /// Returns the decoded artwork, or null if it is still loading.
  GlyphArtwork? resolve(String path) {
    final key = path.trim();
    if (key.isEmpty) return null;
    final cached = _cache[key];
    if (cached != null) return cached;
    warm(key);
    return null;
  }

  /// Starts a background decode. Safe to call from any widget build/paint.
  void warm(String path) {
    final key = path.trim();
    if (key.isEmpty || _cache.containsKey(key) || _inFlight.contains(key)) {
      return;
    }
    _inFlight.add(key);
    _decode(key).then((art) {
      _inFlight.remove(key);
      _cache[key] = art;
      revision.value++;
    }).catchError((_) {
      _inFlight.remove(key);
      _cache[key] = const GlyphArtwork(failed: true);
      revision.value++;
    });
  }

  void warmAll(GlyphStyleConfig config) {
    for (final ov in config.overrides) {
      final asset = ov.asset;
      if (asset != null && asset.isNotEmpty) warm(asset);
    }
  }

  /// Loads the two bundled Icons8 sunrise/sunset glyphs and the classic
  /// fallback set. Called from `main()` so first paint is already warm.
  Future<void> preloadBundled() async {
    warm('assets/glyphs/icons8_sunrise.png');
    warm('assets/glyphs/icons8_sunset.png');
    // Give the decodes one frame to land without blocking startup for long.
    for (var i = 0; i < 20; i++) {
      if (_cache.containsKey('assets/glyphs/icons8_sunrise.png') &&
          _cache.containsKey('assets/glyphs/icons8_sunset.png')) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  Future<GlyphArtwork> _decode(String path) async {
    final Uint8List bytes = await _readBytes(path);
    if (bytes.isEmpty) {
      return const GlyphArtwork(failed: true);
    }
    final lower = path.toLowerCase();
    if (lower.endsWith('.svg')) {
      final info = await vg.loadPicture(SvgBytesLoader(bytes), null);
      if (info.size.width <= 0.0 || info.size.height <= 0.0) {
        return const GlyphArtwork(failed: true);
      }
      return GlyphArtwork(picture: info.picture, size: info.size);
    }
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    return GlyphArtwork(
      image: image,
      size: ui.Size(image.width.toDouble(), image.height.toDouble()),
    );
  }

  Future<Uint8List> _readBytes(String path) async {
    if (path.startsWith('assets/')) {
      final data = await rootBundle.load(path);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final file = _resolveFile(path);
    if (file == null) return Uint8List(0);
    return file.readAsBytes();
  }

  File? _resolveFile(String rawPath) {
    final path = rawPath.trim();
    if (path.isEmpty) return null;
    final direct = File(path);
    if (direct.isAbsolute && direct.existsSync()) return direct;

    final sep = Platform.pathSeparator;
    final candidates = <String>[
      ..._vaultRoots().map((root) => '$root$sep$path'),
      'PARABOLA_VAULT$sep$path',
      '..${sep}PARABOLA_VAULT$sep$path',
      path,
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (file.existsSync()) return file;
    }
    return null;
  }

  List<String> _vaultRoots() {
    final roots = <String>[];
    final env = Platform.environment['PARABOLA_VAULT_DIR']?.trim() ?? '';
    if (env.isNotEmpty) {
      roots.add(env.endsWith('/cases') || env.endsWith('\\cases')
          ? Directory(env).parent.path
          : env);
    }
    final home = Platform.environment['HOME']?.trim() ?? '';
    if (Platform.isMacOS && home.isNotEmpty) {
      roots.add('$home/Library/Application Support/PARABOLA_VAULT');
    }
    if (Platform.isWindows) {
      final localApp =
          (Platform.environment['LOCALAPPDATA']?.trim() ?? '').isNotEmpty
              ? Platform.environment['LOCALAPPDATA']!.trim()
              : (Platform.environment['USERPROFILE']?.trim() ?? '.');
      roots.add('$localApp\\PARABOLA_VAULT');
    }
    final xdg = Platform.environment['XDG_DATA_HOME']?.trim() ?? '';
    if (xdg.isNotEmpty) roots.add('$xdg/PARABOLA_VAULT');
    if (home.isNotEmpty) roots.add('$home/.local/share/PARABOLA_VAULT');
    if (Directory('PARABOLA_VAULT').existsSync()) roots.add('PARABOLA_VAULT');
    if (Directory('../PARABOLA_VAULT').existsSync()) {
      roots.add('../PARABOLA_VAULT');
    }
    return roots;
  }
}
