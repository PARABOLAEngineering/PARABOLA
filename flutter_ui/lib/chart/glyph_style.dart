import 'package:flutter/material.dart' show Color;

/// Normalizes a body name the same way `src/ui_theme.rs` does so a glyph
/// override survives a round-trip through the Rust intent bus.
String normalizeGlyphBody(String raw) => raw
    .trim()
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((part) => part.isNotEmpty)
    .join(' ');

bool _isValidGlyphBody(String body) {
  if (body.isEmpty || body.length > 32) return false;
  return body.runes.every((c) {
    final isDigit = c >= 48 && c <= 57;
    final isLower = c >= 97 && c <= 122;
    final isUpper = c >= 65 && c <= 90;
    return isDigit || isLower || isUpper || c == 32 || c == 45 || c == 95;
  });
}

/// Accepts `#RRGGBB`, `RRGGBB`, `#RGB` and `#RRGGBBAA` (alpha is dropped).
/// Returns the canonical `#RRGGBB` form, or null when the input is not a
/// colour. Doing this in Dart as well as Rust keeps optimistic local edits
/// byte-identical to what the vault will store.
String? normalizeGlyphColorHex(String? raw) {
  final input = (raw ?? '').trim().replaceFirst('#', '');
  if (input.isEmpty) return null;
  final upper = input.toUpperCase();
  final isHex = upper.codeUnits.every(
    (c) => (c >= 48 && c <= 57) || (c >= 65 && c <= 70),
  );
  if (!isHex) return null;
  switch (upper.length) {
    case 3:
      final expanded = StringBuffer();
      for (final c in upper.split('')) {
        expanded.write(c);
        expanded.write(c);
      }
      return '#$expanded';
    case 6:
      return '#$upper';
    case 8:
      return '#${upper.substring(0, 6)}';
    default:
      return null;
  }
}

Color? glyphColorFromHex(String? raw) {
  final hex = normalizeGlyphColorHex(raw);
  if (hex == null) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

String glyphColorToHex(Color color) {
  final argb = color.toARGB32();
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// One body's deviation from the theme's normal glyph.
///
/// Resolution order is `asset` -> `text` -> built-in glyph. `color` applies
/// independently, so a body can be recoloured without changing its symbol.
class GlyphOverrideStyle {
  final String body;
  final String? text;
  final String? asset;
  final String? color;

  const GlyphOverrideStyle({
    required this.body,
    this.text,
    this.asset,
    this.color,
  });

  factory GlyphOverrideStyle.fromWire(Map<String, dynamic> json) {
    final body = normalizeGlyphBody((json['body'] as String?) ?? '');
    final text = (json['text'] as String?)?.trim();
    final asset = (json['asset'] as String?)?.trim();
    final color = normalizeGlyphColorHex(json['color'] as String?);
    return GlyphOverrideStyle(
      body: body,
      text: text == null || text.isEmpty ? null : text,
      asset: asset == null || asset.isEmpty ? null : asset,
      color: color,
    );
  }

  bool get isEmpty => text == null && asset == null && color == null;

  Color? get colorValue => glyphColorFromHex(color);

  GlyphOverrideStyle copyWith({
    String? text,
    String? asset,
    String? color,
    bool clearText = false,
    bool clearAsset = false,
    bool clearColor = false,
  }) =>
      GlyphOverrideStyle(
        body: body,
        text: clearText ? null : (text ?? this.text),
        asset: clearAsset ? null : (asset ?? this.asset),
        color: clearColor ? null : (color ?? this.color),
      );

  Map<String, dynamic> toWire() => <String, dynamic>{
        'body': body,
        if (text != null) 'text': text,
        if (asset != null) 'asset': asset,
        if (color != null) 'color': color,
      };

  @override
  bool operator ==(Object other) =>
      other is GlyphOverrideStyle &&
      other.body == body &&
      other.text == text &&
      other.asset == asset &&
      other.color == color;

  @override
  int get hashCode => Object.hash(body, text, asset, color);
}

/// The glyph packs PARABOLA ships: classic Unicode symbols, the emoji pack, or
/// both together (classic symbols tinted to their emoji's colour, emoji beside
/// them). Users can still type their own symbol or import artwork per body.
enum GlyphPack { classic, emoji, emojiPaired }

GlyphPack normalizeGlyphPack(String? raw) {
  switch ((raw ?? '').trim().toLowerCase().replaceAll('-', '_')) {
    case 'emoji':
    case 'emojis':
    case 'emoji_pack':
      return GlyphPack.emoji;
    case 'emoji_paired':
    case 'emojipaired':
    case 'paired':
    case 'emoji_glyph':
      return GlyphPack.emojiPaired;
    default:
      return GlyphPack.classic;
  }
}

String glyphPackWire(GlyphPack pack) =>
    pack == GlyphPack.emojiPaired ? 'emoji_paired' : pack.name;

/// Chart-wide glyph customisation: the active pack, dynamic Sun/Moon and
/// per-body overrides.
class GlyphStyleConfig {
  final GlyphPack pack;
  final bool dynamicSunMoon;
  final List<GlyphOverrideStyle> overrides;

  const GlyphStyleConfig({
    this.pack = GlyphPack.classic,
    this.dynamicSunMoon = true,
    this.overrides = const [],
  });

  factory GlyphStyleConfig.fromWire(dynamic raw) {
    if (raw is! Map) return const GlyphStyleConfig();
    final json = raw.cast<String, dynamic>();
    final dynamicSunMoon = json['dynamicSunMoon'];
    final rawOverrides = json['overrides'];
    final list = rawOverrides is List ? rawOverrides : const [];
    final parsed = <GlyphOverrideStyle>[];
    for (final entry in list) {
      if (entry is! Map) continue;
      final ov = GlyphOverrideStyle.fromWire(entry.cast<String, dynamic>());
      if (!_isValidGlyphBody(ov.body) || ov.isEmpty) continue;
      final safe = ov.copyWith(
        text: (ov.text?.runes.length ?? 0) > 8 ? null : ov.text,
        clearText: (ov.text?.runes.length ?? 0) > 8,
      );
      final existing = parsed.indexWhere((e) => e.body == safe.body);
      if (existing >= 0) {
        parsed[existing] = safe;
      } else if (parsed.length < 40) {
        parsed.add(safe);
      }
    }
    return GlyphStyleConfig(
      pack: normalizeGlyphPack(json['pack'] as String?),
      dynamicSunMoon: dynamicSunMoon is bool ? dynamicSunMoon : true,
      overrides: parsed,
    );
  }

  Map<String, dynamic> toWire() => <String, dynamic>{
        'pack': glyphPackWire(pack),
        'dynamicSunMoon': dynamicSunMoon,
        'overrides': [for (final ov in overrides) ov.toWire()],
      };

  GlyphOverrideStyle? overrideFor(String? rawBody) {
    final body = normalizeGlyphBody(rawBody ?? '');
    if (body.isEmpty) return null;
    for (final ov in overrides) {
      if (ov.body == body) return ov;
    }
    return null;
  }

  GlyphStyleConfig copyWith({
    GlyphPack? pack,
    bool? dynamicSunMoon,
    List<GlyphOverrideStyle>? overrides,
  }) =>
      GlyphStyleConfig(
        pack: pack ?? this.pack,
        dynamicSunMoon: dynamicSunMoon ?? this.dynamicSunMoon,
        overrides: overrides ?? this.overrides,
      );

  /// Adds or replaces the override for `next.body`. An override with no
  /// text, artwork or colour removes the body instead.
  GlyphStyleConfig withOverride(GlyphOverrideStyle next) {
    final body = normalizeGlyphBody(next.body);
    if (body.isEmpty || !_isValidGlyphBody(body)) return this;
    final normalized = next.copyWith();
    final clean = <GlyphOverrideStyle>[];
    var replaced = false;
    for (final ov in overrides) {
      if (normalizeGlyphBody(ov.body) == body) {
        replaced = true;
        if (!next.isEmpty) {
          clean.add(GlyphOverrideStyle(
            body: body,
            text: normalized.text,
            asset: normalized.asset,
            color: normalized.color,
          ));
        }
      } else {
        clean.add(
          ov.body == normalizeGlyphBody(ov.body)
              ? ov
              : GlyphOverrideStyle(
                  body: normalizeGlyphBody(ov.body),
                  text: ov.text,
                  asset: ov.asset,
                  color: ov.color,
                ),
        );
      }
    }
    if (!replaced && !next.isEmpty && clean.length < 40) {
      clean.add(GlyphOverrideStyle(
        body: body,
        text: normalized.text,
        asset: normalized.asset,
        color: normalized.color,
      ));
    }
    return copyWith(overrides: clean);
  }

  GlyphStyleConfig withoutOverride(String rawBody) {
    final body = normalizeGlyphBody(rawBody);
    return copyWith(
      overrides: [
        for (final ov in overrides)
          if (ov.body != body) ov,
      ],
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! GlyphStyleConfig) return false;
    if (other.pack != pack) return false;
    if (other.dynamicSunMoon != dynamicSunMoon) return false;
    if (other.overrides.length != overrides.length) return false;
    for (var i = 0; i < overrides.length; i++) {
      if (other.overrides[i] != overrides[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        pack,
        dynamicSunMoon,
        Object.hashAll(overrides),
      );
}
