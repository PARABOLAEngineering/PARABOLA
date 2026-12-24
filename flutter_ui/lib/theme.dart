import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kDebugMode;
import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'chart/glyph_assets.dart';
import 'chart/glyph_style.dart';
import 'ffi_bridge.dart';
import 'l10n/generated/app_localizations.dart';
import 'l10n/kb_localizer.dart';
import 'models/varga_catalog.dart';
export 'design_tokens.dart';
export 'models/varga_catalog.dart';

const String kDefaultThemeId = 'cupertino_dark';

/// Complete theme token set shared across Flutter widgets, CustomPainters,
/// Cast screens, QR sheets, and Rust UI preference persistence.
class ParabolaThemePalette extends ThemeExtension<ParabolaThemePalette> {
  final String id;
  final String name;
  final String subtitle;
  final bool isBuiltin;
  final bool isDark;
  final bool isColorblindSafe;
  final String surfaceStyle; // apple_frosted | flat_high_contrast | classic_observatory
  final double cornerRadius;
  final bool useAspectDashPatterns;

  final Color background;
  final Color appBarSurface;
  final Color surface;
  final Color surfaceHighlight;
  final Color primary;
  final Color secondary;
  final Color text;
  final Color textMuted;
  final Color gold;
  final Color warning;
  final Color error;
  final Color success;
  final Color border;

  final Color fireElement;
  final Color earthElement;
  final Color airElement;
  final Color waterElement;

  final Color aspectConjunction;
  final Color aspectOpposition;
  final Color aspectTrine;
  final Color aspectSquare;
  final Color aspectSextile;
  final Color aspectQuincunx;

  const ParabolaThemePalette({
    required this.id,
    required this.name,
    required this.subtitle,
    this.isBuiltin = false,
    this.isDark = true,
    this.isColorblindSafe = false,
    this.surfaceStyle = 'apple_frosted',
    this.cornerRadius = 16.0,
    this.useAspectDashPatterns = false,
    required this.background,
    required this.appBarSurface,
    required this.surface,
    required this.surfaceHighlight,
    required this.primary,
    required this.secondary,
    required this.text,
    required this.textMuted,
    required this.gold,
    required this.warning,
    required this.error,
    required this.success,
    required this.border,
    required this.fireElement,
    required this.earthElement,
    required this.airElement,
    required this.waterElement,
    required this.aspectConjunction,
    required this.aspectOpposition,
    required this.aspectTrine,
    required this.aspectSquare,
    required this.aspectSextile,
    required this.aspectQuincunx,
  });

  /// Accent colour for *text*, as opposed to fills and icons.
  ///
  /// Light-mode accents (e.g. Cupertino `#007AFF`) clear the 3:1 non-text
  /// rule but not WCAG AA 4.5:1 when used as body/label text. This darkens the
  /// accent just enough to pass against [surface] while keeping the brighter
  /// [primary] for bars, pills and iconography — the same split Apple uses
  /// between `systemBlue` fills and darker link text.
  Color get primaryText {
    if (isDark) return primary;
    var candidate = primary;
    for (var step = 0; step < 24; step++) {
      if (ThemeContrastSummary.contrastRatio(candidate, surface) >= 4.5) {
        break;
      }
      candidate = Color.lerp(candidate, Colors.black, 0.08)!;
    }
    return candidate;
  }

  List<Color> get zodiacElementColors => [
        fireElement,
        earthElement,
        airElement,
        waterElement,
        fireElement,
        earthElement,
        airElement,
        waterElement,
        fireElement,
        earthElement,
        airElement,
        waterElement,
      ];

  Color aspectColor(String aspectName) {
    final norm = aspectName.toLowerCase();
    if (norm.contains('conj')) return aspectConjunction;
    if (norm.contains('opp')) return aspectOpposition;
    if (norm.contains('trine')) return aspectTrine;
    if (norm.contains('sesqui') || norm.contains('semisquare') || norm.contains('square')) {
      return aspectSquare;
    }
    if (norm.contains('sext') || norm.contains('quint')) return aspectSextile;
    if (norm.contains('quincunx') || norm.contains('inconjunct')) return aspectQuincunx;
    return textMuted;
  }

  /// This palette's colour for a [kChartColorKeys] key.
  Color chartColor(String key) => switch (key) {
        'fire' => fireElement,
        'earth' => earthElement,
        'air' => airElement,
        'water' => waterElement,
        'conjunction' => aspectConjunction,
        'opposition' => aspectOpposition,
        'trine' => aspectTrine,
        'square' => aspectSquare,
        'sextile' => aspectSextile,
        'quincunx' => aspectQuincunx,
        _ => textMuted,
      };

  /// This palette with chart colours set over it ([kChartColorKeys] → "#RRGGBB").
  ParabolaThemePalette withChartColors(Map<String, String> c) {
    if (c.isEmpty) return this;
    Color? at(String k) => c[k] == null ? null : parseHex(c[k]!, chartColor(k));
    return copyWith(
      fireElement: at('fire'),
      earthElement: at('earth'),
      airElement: at('air'),
      waterElement: at('water'),
      aspectConjunction: at('conjunction'),
      aspectOpposition: at('opposition'),
      aspectTrine: at('trine'),
      aspectSquare: at('square'),
      aspectSextile: at('sextile'),
      aspectQuincunx: at('quincunx'),
    );
  }

  static Color parseHex(String raw, Color fallback) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final v = int.tryParse(cleaned, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    } else if (cleaned.length == 8) {
      final v = int.tryParse(cleaned, radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  static String formatHex(Color c) {
    final a = (c.a * 255.0).round().clamp(0, 255);
    final r = (c.r * 255.0).round().clamp(0, 255);
    final g = (c.g * 255.0).round().clamp(0, 255);
    final b = (c.b * 255.0).round().clamp(0, 255);
    String hex2(int x) => x.toRadixString(16).padLeft(2, '0').toUpperCase();
    return a == 255
        ? '#${hex2(r)}${hex2(g)}${hex2(b)}'
        : '#${hex2(a)}${hex2(r)}${hex2(g)}${hex2(b)}';
  }

  factory ParabolaThemePalette.fromWire(Map<String, dynamic> j) {
    const d = kCupertinoMidnightPalette;
    Color col(String k, Color fb) =>
        j[k] is String ? parseHex(j[k] as String, fb) : fb;
    return ParabolaThemePalette(
      id: (j['id'] as String?) ?? 'custom_theme',
      name: (j['name'] as String?) ?? 'Custom Theme',
      subtitle: (j['subtitle'] as String?) ?? 'User theme',
      isBuiltin: j['isBuiltin'] == true,
      isDark: j['isDark'] != false,
      isColorblindSafe: j['isColorblindSafe'] == true,
      surfaceStyle: (j['surfaceStyle'] as String?) ?? 'apple_frosted',
      cornerRadius: (j['cornerRadius'] as num?)?.toDouble() ?? 16.0,
      useAspectDashPatterns: j['useAspectDashPatterns'] == true,
      background: col('background', d.background),
      appBarSurface: col('appBarSurface', d.appBarSurface),
      surface: col('surface', d.surface),
      surfaceHighlight: col('surfaceHighlight', d.surfaceHighlight),
      primary: col('primary', d.primary),
      secondary: col('secondary', d.secondary),
      text: col('text', d.text),
      textMuted: col('textMuted', d.textMuted),
      gold: col('gold', d.gold),
      warning: col('warning', d.warning),
      error: col('error', d.error),
      success: col('success', d.success),
      border: col('border', d.border),
      fireElement: col('fireElement', d.fireElement),
      earthElement: col('earthElement', d.earthElement),
      airElement: col('airElement', d.airElement),
      waterElement: col('waterElement', d.waterElement),
      aspectConjunction: col('aspectConjunction', d.aspectConjunction),
      aspectOpposition: col('aspectOpposition', d.aspectOpposition),
      aspectTrine: col('aspectTrine', d.aspectTrine),
      aspectSquare: col('aspectSquare', d.aspectSquare),
      aspectSextile: col('aspectSextile', d.aspectSextile),
      aspectQuincunx: col('aspectQuincunx', d.aspectQuincunx),
    );
  }

  Map<String, dynamic> toWire() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'isBuiltin': isBuiltin,
        'isDark': isDark,
        'isColorblindSafe': isColorblindSafe,
        'surfaceStyle': surfaceStyle,
        'cornerRadius': cornerRadius,
        'useAspectDashPatterns': useAspectDashPatterns,
        'background': formatHex(background),
        'appBarSurface': formatHex(appBarSurface),
        'surface': formatHex(surface),
        'surfaceHighlight': formatHex(surfaceHighlight),
        'primary': formatHex(primary),
        'secondary': formatHex(secondary),
        'text': formatHex(text),
        'textMuted': formatHex(textMuted),
        'gold': formatHex(gold),
        'warning': formatHex(warning),
        'error': formatHex(error),
        'success': formatHex(success),
        'border': formatHex(border),
        'fireElement': formatHex(fireElement),
        'earthElement': formatHex(earthElement),
        'airElement': formatHex(airElement),
        'waterElement': formatHex(waterElement),
        'aspectConjunction': formatHex(aspectConjunction),
        'aspectOpposition': formatHex(aspectOpposition),
        'aspectTrine': formatHex(aspectTrine),
        'aspectSquare': formatHex(aspectSquare),
        'aspectSextile': formatHex(aspectSextile),
        'aspectQuincunx': formatHex(aspectQuincunx),
      };

  @override
  ParabolaThemePalette copyWith({
    String? id,
    String? name,
    String? subtitle,
    bool? isBuiltin,
    bool? isDark,
    bool? isColorblindSafe,
    String? surfaceStyle,
    double? cornerRadius,
    bool? useAspectDashPatterns,
    Color? background,
    Color? appBarSurface,
    Color? surface,
    Color? surfaceHighlight,
    Color? primary,
    Color? secondary,
    Color? text,
    Color? textMuted,
    Color? gold,
    Color? warning,
    Color? error,
    Color? success,
    Color? border,
    Color? fireElement,
    Color? earthElement,
    Color? airElement,
    Color? waterElement,
    Color? aspectConjunction,
    Color? aspectOpposition,
    Color? aspectTrine,
    Color? aspectSquare,
    Color? aspectSextile,
    Color? aspectQuincunx,
  }) {
    return ParabolaThemePalette(
      id: id ?? this.id,
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      isDark: isDark ?? this.isDark,
      isColorblindSafe: isColorblindSafe ?? this.isColorblindSafe,
      surfaceStyle: surfaceStyle ?? this.surfaceStyle,
      cornerRadius: cornerRadius ?? this.cornerRadius,
      useAspectDashPatterns:
          useAspectDashPatterns ?? this.useAspectDashPatterns,
      background: background ?? this.background,
      appBarSurface: appBarSurface ?? this.appBarSurface,
      surface: surface ?? this.surface,
      surfaceHighlight: surfaceHighlight ?? this.surfaceHighlight,
      primary: primary ?? this.primary,
      secondary: secondary ?? this.secondary,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      gold: gold ?? this.gold,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      success: success ?? this.success,
      border: border ?? this.border,
      fireElement: fireElement ?? this.fireElement,
      earthElement: earthElement ?? this.earthElement,
      airElement: airElement ?? this.airElement,
      waterElement: waterElement ?? this.waterElement,
      aspectConjunction: aspectConjunction ?? this.aspectConjunction,
      aspectOpposition: aspectOpposition ?? this.aspectOpposition,
      aspectTrine: aspectTrine ?? this.aspectTrine,
      aspectSquare: aspectSquare ?? this.aspectSquare,
      aspectSextile: aspectSextile ?? this.aspectSextile,
      aspectQuincunx: aspectQuincunx ?? this.aspectQuincunx,
    );
  }

  @override
  ParabolaThemePalette lerp(
      covariant ThemeExtension<ParabolaThemePalette>? other, double t) {
    if (other is! ParabolaThemePalette) return this;
    return ParabolaThemePalette(
      id: t < 0.5 ? id : other.id,
      name: t < 0.5 ? name : other.name,
      subtitle: t < 0.5 ? subtitle : other.subtitle,
      isBuiltin: t < 0.5 ? isBuiltin : other.isBuiltin,
      isDark: t < 0.5 ? isDark : other.isDark,
      isColorblindSafe: t < 0.5 ? isColorblindSafe : other.isColorblindSafe,
      surfaceStyle: t < 0.5 ? surfaceStyle : other.surfaceStyle,
      cornerRadius: cornerRadius + (other.cornerRadius - cornerRadius) * t,
      useAspectDashPatterns:
          t < 0.5 ? useAspectDashPatterns : other.useAspectDashPatterns,
      background: Color.lerp(background, other.background, t)!,
      appBarSurface: Color.lerp(appBarSurface, other.appBarSurface, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHighlight:
          Color.lerp(surfaceHighlight, other.surfaceHighlight, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      success: Color.lerp(success, other.success, t)!,
      border: Color.lerp(border, other.border, t)!,
      fireElement: Color.lerp(fireElement, other.fireElement, t)!,
      earthElement: Color.lerp(earthElement, other.earthElement, t)!,
      airElement: Color.lerp(airElement, other.airElement, t)!,
      waterElement: Color.lerp(waterElement, other.waterElement, t)!,
      aspectConjunction:
          Color.lerp(aspectConjunction, other.aspectConjunction, t)!,
      aspectOpposition:
          Color.lerp(aspectOpposition, other.aspectOpposition, t)!,
      aspectTrine: Color.lerp(aspectTrine, other.aspectTrine, t)!,
      aspectSquare: Color.lerp(aspectSquare, other.aspectSquare, t)!,
      aspectSextile: Color.lerp(aspectSextile, other.aspectSextile, t)!,
      aspectQuincunx: Color.lerp(aspectQuincunx, other.aspectQuincunx, t)!,
    );
  }
}

const ParabolaThemePalette kCupertinoMidnightPalette = ParabolaThemePalette(
  id: 'cupertino_dark',
  name: 'Cupertino Midnight',
  subtitle: 'Default Apple HIG dark surfaces, system blue & translucent chrome',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 16.0,
  useAspectDashPatterns: false,
  background: Color(0xFF0B0C0F),
  appBarSurface: Color(0xFF161618),
  surface: Color(0xFF1C1C1E),
  surfaceHighlight: Color(0xFF2C2C2E),
  primary: Color(0xFF0A84FF),
  secondary: Color(0xFF64D2FF),
  text: Color(0xFFF5F5F7),
  textMuted: Color(0xFFA1A1AA),
  gold: Color(0xFFFFD60A),
  warning: Color(0xFFFF9F0A),
  error: Color(0xFFFF453A),
  success: Color(0xFF30D158),
  border: Color(0xFF38383A),
  fireElement: Color(0xFFFF6961),
  earthElement: Color(0xFF30D158),
  airElement: Color(0xFFFFD60A),
  waterElement: Color(0xFF5AC8FA),
  aspectConjunction: Color(0xFFFFD60A),
  aspectOpposition: Color(0xFFFF453A),
  aspectTrine: Color(0xFF30D158),
  aspectSquare: Color(0xFFFF6961),
  aspectSextile: Color(0xFF64D2FF),
  aspectQuincunx: Color(0xFFBF5AF2),
);

const ParabolaThemePalette kCupertinoDaylightPalette = ParabolaThemePalette(
  id: 'cupertino_light',
  name: 'Cupertino Daylight',
  subtitle: 'Apple HIG light grouped cards, crisp graphite typography & vibrancy',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 16.0,
  useAspectDashPatterns: false,
  background: Color(0xFFF2F2F7),
  appBarSurface: Color(0xFFF9F9FB),
  surface: Color(0xFFFFFFFF),
  surfaceHighlight: Color(0xFFE5E5EA),
  primary: Color(0xFF007AFF),
  secondary: Color(0xFF0066CC),
  text: Color(0xFF1D1D1F),
  textMuted: Color(0xFF5C5C62),
  gold: Color(0xFFB25000),
  warning: Color(0xFFC93400),
  error: Color(0xFFD70015),
  success: Color(0xFF1F7A38),
  border: Color(0xFFD1D1D6),
  fireElement: Color(0xFFD70015),
  earthElement: Color(0xFF1F7A38),
  airElement: Color(0xFFB25000),
  waterElement: Color(0xFF007AFF),
  aspectConjunction: Color(0xFFB25000),
  aspectOpposition: Color(0xFFD70015),
  aspectTrine: Color(0xFF1F7A38),
  aspectSquare: Color(0xFFC93400),
  aspectSextile: Color(0xFF007AFF),
  aspectQuincunx: Color(0xFF8944AB),
);

const ParabolaThemePalette kOkabeItoColorblindPalette = ParabolaThemePalette(
  id: 'colorblind_okabe_ito',
  name: 'Okabe–Ito Colorblind Safe',
  subtitle:
      'Deuteranopia, protanopia & tritanopia safe palette + distinct aspect dash geometry',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: true,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 16.0,
  useAspectDashPatterns: true,
  background: Color(0xFF0D1117),
  appBarSurface: Color(0xFF121822),
  surface: Color(0xFF18202C),
  surfaceHighlight: Color(0xFF222D3D),
  primary: Color(0xFF56B4E9),
  secondary: Color(0xFFF0E442),
  text: Color(0xFFF7FAFC),
  textMuted: Color(0xFFB0BAC9),
  gold: Color(0xFFF0E442),
  warning: Color(0xFFE69F00),
  error: Color(0xFFD55E00),
  success: Color(0xFF56B4E9),
  border: Color(0xFF364459),
  fireElement: Color(0xFFD55E00),
  earthElement: Color(0xFFE69F00),
  airElement: Color(0xFFF0E442),
  waterElement: Color(0xFF56B4E9),
  aspectConjunction: Color(0xFFF0E442),
  aspectOpposition: Color(0xFFD55E00),
  aspectTrine: Color(0xFF56B4E9),
  aspectSquare: Color(0xFFE69F00),
  aspectSextile: Color(0xFFCC79A7),
  aspectQuincunx: Color(0xFFC7D2E0),
);

const ParabolaThemePalette kHighContrastAaaPalette = ParabolaThemePalette(
  id: 'high_contrast_aaa',
  name: 'WCAG AAA High Contrast',
  subtitle:
      'Maximum 21:1 text contrast, crisp borders & aspect geometry for low vision',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: true,
  surfaceStyle: 'flat_high_contrast',
  cornerRadius: 12.0,
  useAspectDashPatterns: true,
  background: Color(0xFF000000),
  appBarSurface: Color(0xFF050505),
  surface: Color(0xFF0A0A0A),
  surfaceHighlight: Color(0xFF1C1C1E),
  primary: Color(0xFFFFD60A),
  secondary: Color(0xFF64D2FF),
  text: Color(0xFFFFFFFF),
  textMuted: Color(0xFFE2E8F0),
  gold: Color(0xFFFFD60A),
  warning: Color(0xFFFFB340),
  error: Color(0xFFFF6961),
  success: Color(0xFF5EE685),
  border: Color(0xFF8E8E93),
  fireElement: Color(0xFFFF6961),
  earthElement: Color(0xFFFFD60A),
  airElement: Color(0xFFFFFFFF),
  waterElement: Color(0xFF64D2FF),
  aspectConjunction: Color(0xFFFFFFFF),
  aspectOpposition: Color(0xFFFF6961),
  aspectTrine: Color(0xFF64D2FF),
  aspectSquare: Color(0xFFFFD60A),
  aspectSextile: Color(0xFFFF85C0),
  aspectQuincunx: Color(0xFFD1D6DF),
);

const ParabolaThemePalette kObsidianClassicPalette = ParabolaThemePalette(
  id: 'obsidian_classic',
  name: 'Obsidian Classic',
  subtitle: 'Original PARABOLA deep obsidian observatory aesthetic',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'classic_observatory',
  cornerRadius: 14.0,
  useAspectDashPatterns: false,
  background: Color(0xFF070B12),
  appBarSurface: Color(0xFF0A101B),
  surface: Color(0xFF0F1623),
  surfaceHighlight: Color(0xFF172133),
  primary: Color(0xFF5E8BFF),
  secondary: Color(0xFF7CE0F4),
  text: Color(0xFFEDF2FA),
  textMuted: Color(0xFF8E9BB5),
  gold: Color(0xFFF3C969),
  warning: Color(0xFFF0A952),
  error: Color(0xFFFF6B81),
  success: Color(0xFF3DDC97),
  border: Color(0xFF2E3A4D),
  fireElement: Color(0xFFFF6B6B),
  earthElement: Color(0xFF6BCB77),
  airElement: Color(0xFFFFD93D),
  waterElement: Color(0xFF4D9FFF),
  aspectConjunction: Color(0xFFF3C969),
  aspectOpposition: Color(0xFFFF4A6B),
  aspectTrine: Color(0xFF00E676),
  aspectSquare: Color(0xFFFF6B6B),
  aspectSextile: Color(0xFF00F0FF),
  aspectQuincunx: Color(0xFFAA88FF),
);

const ParabolaThemePalette kLiquidGlassPalette = ParabolaThemePalette(
  id: 'liquid_glass',
  name: 'Liquid Glass',
  subtitle:
      'Refractive specular glass panels, floating luminous chrome & deep prism backdrop',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'liquid_glass',
  cornerRadius: 22.0,
  useAspectDashPatterns: false,
  background: Color(0xFF07111F),
  appBarSurface: Color(0xFF0D1C31),
  surface: Color(0xFF12243D),
  surfaceHighlight: Color(0xFF1C3456),
  primary: Color(0xFF5AC8FA),
  secondary: Color(0xFF8EE3FF),
  text: Color(0xFFF5FAFF),
  textMuted: Color(0xFFAEC4DE),
  gold: Color(0xFFFFE066),
  warning: Color(0xFFFFB340),
  error: Color(0xFFFF5E7E),
  success: Color(0xFF4CE8A2),
  border: Color(0xFF67A7DB),
  fireElement: Color(0xFFFF6E7F),
  earthElement: Color(0xFF4CE8A2),
  airElement: Color(0xFFFFE066),
  waterElement: Color(0xFF5AC8FA),
  aspectConjunction: Color(0xFFFFE066),
  aspectOpposition: Color(0xFFFF5E7E),
  aspectTrine: Color(0xFF4CE8A2),
  aspectSquare: Color(0xFFFF8A5B),
  aspectSextile: Color(0xFF7CE8FF),
  aspectQuincunx: Color(0xFFC996FF),
);

const ParabolaThemePalette kFrostedGlassPalette = ParabolaThemePalette(
  id: 'frosted_glass',
  name: 'Frosted Glass',
  subtitle:
      'Heavy satin frosted acrylic panes, soft diffused blur & airy glacial surfaces',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'heavy_frosted',
  cornerRadius: 18.0,
  useAspectDashPatterns: false,
  background: Color(0xFFE2EBF5),
  appBarSurface: Color(0xFFEDF3FA),
  surface: Color(0xFFF4F8FD),
  surfaceHighlight: Color(0xFFDCE6F2),
  primary: Color(0xFF0063CC),
  secondary: Color(0xFF0E7C9E),
  text: Color(0xFF101A26),
  textMuted: Color(0xFF3D4F63),
  gold: Color(0xFF9E5300),
  warning: Color(0xFFB84000),
  error: Color(0xFFC4162A),
  success: Color(0xFF166E3F),
  border: Color(0xFFB7C8DC),
  fireElement: Color(0xFFC4162A),
  earthElement: Color(0xFF166E3F),
  airElement: Color(0xFF9E5300),
  waterElement: Color(0xFF0063CC),
  aspectConjunction: Color(0xFF9E5300),
  aspectOpposition: Color(0xFFC4162A),
  aspectTrine: Color(0xFF166E3F),
  aspectSquare: Color(0xFFC24A0A),
  aspectSextile: Color(0xFF0063CC),
  aspectQuincunx: Color(0xFF7B3FA0),
);

const ParabolaThemePalette kNeonHackerPalette = ParabolaThemePalette(
  id: 'neon_hacker',
  name: 'Neon Terminal',
  subtitle:
      'Ultra-dark cyber console, glowing phosphor neon green & sharp terminal geometry',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'hacker_terminal',
  cornerRadius: 6.0,
  useAspectDashPatterns: false,
  background: Color(0xFF030805),
  appBarSurface: Color(0xFF050E08),
  surface: Color(0xFF08140C),
  surfaceHighlight: Color(0xFF0F2417),
  primary: Color(0xFF00FF66),
  secondary: Color(0xFF39FF14),
  text: Color(0xFFD8FFE4),
  textMuted: Color(0xFF6CE59A),
  gold: Color(0xFFC6FF00),
  warning: Color(0xFFFFB000),
  error: Color(0xFFFF2A6D),
  success: Color(0xFF00FF66),
  border: Color(0xFF1B5E34),
  fireElement: Color(0xFFFF2A6D),
  earthElement: Color(0xFF00FF66),
  airElement: Color(0xFFC6FF00),
  waterElement: Color(0xFF00F0FF),
  aspectConjunction: Color(0xFFC6FF00),
  aspectOpposition: Color(0xFFFF2A6D),
  aspectTrine: Color(0xFF00FF66),
  aspectSquare: Color(0xFFFF6B00),
  aspectSextile: Color(0xFF00F0FF),
  aspectQuincunx: Color(0xFFB967FF),
);


const ParabolaThemePalette kKawaiiBlossomPalette = ParabolaThemePalette(
  id: 'kawaii_blossom',
  name: 'Kawaii Blossom',
  subtitle:
      'Gentle Material 3 pink, rounded sakura cards, soft plum type & candy accents',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 24.0,
  useAspectDashPatterns: false,
  background: Color(0xFFFFF1F6),
  appBarSurface: Color(0xFFFFE8F1),
  surface: Color(0xFFFFFFFF),
  surfaceHighlight: Color(0xFFFFE0EC),
  primary: Color(0xFFD81B60),
  secondary: Color(0xFF8E24AA),
  text: Color(0xFF3B1E2B),
  textMuted: Color(0xFF6E4C5D),
  gold: Color(0xFFA15C00),
  warning: Color(0xFFA84A00),
  error: Color(0xFFC62828),
  success: Color(0xFF1B7A43),
  border: Color(0xFFF2BDD2),
  fireElement: Color(0xFFD81B60),
  earthElement: Color(0xFF1B7A43),
  airElement: Color(0xFFA15C00),
  waterElement: Color(0xFF0277BD),
  aspectConjunction: Color(0xFFA15C00),
  aspectOpposition: Color(0xFFC62828),
  aspectTrine: Color(0xFF1B7A43),
  aspectSquare: Color(0xFFC2410C),
  aspectSextile: Color(0xFF0277BD),
  aspectQuincunx: Color(0xFF8E24AA),
);

const ParabolaThemePalette kGentleVioletPalette = ParabolaThemePalette(
  id: 'gentle_violet',
  name: 'Gentle Violet',
  subtitle: 'Soft lavender dusk, low-glare violet surfaces & warm moonlit accents',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFF16121F),
  appBarSurface: Color(0xFF1C1727),
  surface: Color(0xFF211B2E),
  surfaceHighlight: Color(0xFF2C2440),
  primary: Color(0xFFB9A2FF),
  secondary: Color(0xFFE3B5F5),
  text: Color(0xFFF4EFFC),
  textMuted: Color(0xFFBDB2D1),
  gold: Color(0xFFF0D08A),
  warning: Color(0xFFF3B16C),
  error: Color(0xFFFF8FA3),
  success: Color(0xFF94D9AE),
  border: Color(0xFF3E3456),
  fireElement: Color(0xFFFF9E8A),
  earthElement: Color(0xFF94D9AE),
  airElement: Color(0xFFF0D08A),
  waterElement: Color(0xFF9CC8FF),
  aspectConjunction: Color(0xFFF0D08A),
  aspectOpposition: Color(0xFFFF8FA3),
  aspectTrine: Color(0xFF94D9AE),
  aspectSquare: Color(0xFFFF9E8A),
  aspectSextile: Color(0xFF9CC8FF),
  aspectQuincunx: Color(0xFFD7A6FF),
);

const ParabolaThemePalette kLilacHazePalette = ParabolaThemePalette(
  id: 'lilac_haze',
  name: 'Lilac Haze',
  subtitle: 'Soft lilac paper, deep plum ink & lavender light',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFFF6F1FB),
  appBarSurface: Color(0xFFF1EAF9),
  surface: Color(0xFFFFFFFF),
  surfaceHighlight: Color(0xFFEDE3F7),
  primary: Color(0xFF7442A8),
  secondary: Color(0xFF8E3F8C),
  text: Color(0xFF2A1B3D),
  textMuted: Color(0xFF5E4D72),
  gold: Color(0xFF8A5A00),
  warning: Color(0xFF9A4A00),
  error: Color(0xFFB3261E),
  success: Color(0xFF2E6B3F),
  border: Color(0xFFCDBDE0),
  fireElement: Color(0xFFB2402A),
  earthElement: Color(0xFF3F6B2E),
  airElement: Color(0xFF8A5A00),
  waterElement: Color(0xFF1F5F99),
  aspectConjunction: Color(0xFF8A5A00),
  aspectOpposition: Color(0xFFB3261E),
  aspectTrine: Color(0xFF2E6B3F),
  aspectSquare: Color(0xFFB2402A),
  aspectSextile: Color(0xFF1F5F99),
  aspectQuincunx: Color(0xFF7442A8),
);

const ParabolaThemePalette kLilacNightPalette = ParabolaThemePalette(
  id: 'lilac_night',
  name: 'Lilac Night',
  subtitle: 'Aubergine dusk with pink-lilac starlight',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFF1A1220),
  appBarSurface: Color(0xFF201627),
  surface: Color(0xFF261A2F),
  surfaceHighlight: Color(0xFF33243F),
  primary: Color(0xFFD4B3F5),
  secondary: Color(0xFFF2B8E0),
  text: Color(0xFFF7EEFB),
  textMuted: Color(0xFFC7B5D3),
  gold: Color(0xFFF2D28C),
  warning: Color(0xFFF5B27A),
  error: Color(0xFFFF94A8),
  success: Color(0xFF9EDDB4),
  border: Color(0xFF4A3858),
  fireElement: Color(0xFFFFA08C),
  earthElement: Color(0xFF9EDDB4),
  airElement: Color(0xFFF2D28C),
  waterElement: Color(0xFFA3CBFF),
  aspectConjunction: Color(0xFFF2D28C),
  aspectOpposition: Color(0xFFFF94A8),
  aspectTrine: Color(0xFF9EDDB4),
  aspectSquare: Color(0xFFFFA08C),
  aspectSextile: Color(0xFFA3CBFF),
  aspectQuincunx: Color(0xFFE0B0FF),
);

const ParabolaThemePalette kSageGardenPalette = ParabolaThemePalette(
  id: 'sage_garden',
  name: 'Sage Garden',
  subtitle: 'Warm cream, muted sage & pressed-leaf greens',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFFF5F3EA),
  appBarSurface: Color(0xFFEEEDE1),
  surface: Color(0xFFFFFEF8),
  surfaceHighlight: Color(0xFFE6E9DA),
  primary: Color(0xFF3E6B4A),
  secondary: Color(0xFF5A6B2E),
  text: Color(0xFF1F2A1F),
  textMuted: Color(0xFF4C5A4B),
  gold: Color(0xFF7A5C00),
  warning: Color(0xFF8F4E00),
  error: Color(0xFFA8322A),
  success: Color(0xFF2F6B3A),
  border: Color(0xFFC3CBB2),
  fireElement: Color(0xFFA4432B),
  earthElement: Color(0xFF4C6B23),
  airElement: Color(0xFF7A5C00),
  waterElement: Color(0xFF2B5E8A),
  aspectConjunction: Color(0xFF7A5C00),
  aspectOpposition: Color(0xFFA8322A),
  aspectTrine: Color(0xFF2F6B3A),
  aspectSquare: Color(0xFFA4432B),
  aspectSextile: Color(0xFF2B5E8A),
  aspectQuincunx: Color(0xFF6E4A8C),
);

const ParabolaThemePalette kOceanDepthsPalette = ParabolaThemePalette(
  id: 'ocean_depths',
  name: 'Ocean Depths',
  subtitle: 'Midnight navy, bioluminescent teal & sea glass',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFF0A1621),
  appBarSurface: Color(0xFF0E1C29),
  surface: Color(0xFF122331),
  surfaceHighlight: Color(0xFF1A3042),
  primary: Color(0xFF5FD4D0),
  secondary: Color(0xFF8EC9FF),
  text: Color(0xFFEAF4FA),
  textMuted: Color(0xFFA9C0CF),
  gold: Color(0xFFF0CF84),
  warning: Color(0xFFF5B072),
  error: Color(0xFFFF8C99),
  success: Color(0xFF7FE0B0),
  border: Color(0xFF28435A),
  fireElement: Color(0xFFFF9C86),
  earthElement: Color(0xFF7FE0B0),
  airElement: Color(0xFFF0CF84),
  waterElement: Color(0xFF8EC9FF),
  aspectConjunction: Color(0xFFF0CF84),
  aspectOpposition: Color(0xFFFF8C99),
  aspectTrine: Color(0xFF7FE0B0),
  aspectSquare: Color(0xFFFF9C86),
  aspectSextile: Color(0xFF8EC9FF),
  aspectQuincunx: Color(0xFFC9A8FF),
);

const ParabolaThemePalette kDesertDawnPalette = ParabolaThemePalette(
  id: 'desert_dawn',
  name: 'Desert Dawn',
  subtitle: 'Sunlit sand, terracotta & apricot sky',
  isBuiltin: true,
  isDark: false,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFFFBF4EA),
  appBarSurface: Color(0xFFF6ECDD),
  surface: Color(0xFFFFFBF5),
  surfaceHighlight: Color(0xFFF2E3CF),
  primary: Color(0xFFA2462A),
  secondary: Color(0xFF8A5300),
  text: Color(0xFF2E1E14),
  textMuted: Color(0xFF654C3B),
  gold: Color(0xFF7D5800),
  warning: Color(0xFF8F4A00),
  error: Color(0xFFAE2A2A),
  success: Color(0xFF3A6630),
  border: Color(0xFFDEC6AA),
  fireElement: Color(0xFFA2462A),
  earthElement: Color(0xFF4F6626),
  airElement: Color(0xFF7D5800),
  waterElement: Color(0xFF245E86),
  aspectConjunction: Color(0xFF7D5800),
  aspectOpposition: Color(0xFFAE2A2A),
  aspectTrine: Color(0xFF3A6630),
  aspectSquare: Color(0xFFA2462A),
  aspectSextile: Color(0xFF245E86),
  aspectQuincunx: Color(0xFF7A4688),
);

const ParabolaThemePalette kEmberNoirPalette = ParabolaThemePalette(
  id: 'ember_noir',
  name: 'Ember Noir',
  subtitle: 'Charcoal hearth, glowing embers & smoke',
  isBuiltin: true,
  isDark: true,
  isColorblindSafe: false,
  surfaceStyle: 'apple_frosted',
  cornerRadius: 20.0,
  useAspectDashPatterns: false,
  background: Color(0xFF141212),
  appBarSurface: Color(0xFF1A1716),
  surface: Color(0xFF201C1B),
  surfaceHighlight: Color(0xFF2C2624),
  primary: Color(0xFFFF8A4C),
  secondary: Color(0xFFFFB070),
  text: Color(0xFFF6EEEA),
  textMuted: Color(0xFFBFB0A8),
  gold: Color(0xFFF2C86A),
  warning: Color(0xFFFFB066),
  error: Color(0xFFFF7A7A),
  success: Color(0xFF8FD9A0),
  border: Color(0xFF433834),
  fireElement: Color(0xFFFF8A4C),
  earthElement: Color(0xFF8FD9A0),
  airElement: Color(0xFFF2C86A),
  waterElement: Color(0xFF8CC4FF),
  aspectConjunction: Color(0xFFF2C86A),
  aspectOpposition: Color(0xFFFF7A7A),
  aspectTrine: Color(0xFF8FD9A0),
  aspectSquare: Color(0xFFFF8A4C),
  aspectSextile: Color(0xFF8CC4FF),
  aspectQuincunx: Color(0xFFD2A8FF),
);

const List<ParabolaThemePalette> kBuiltinThemes = [
  kCupertinoMidnightPalette,
  kCupertinoDaylightPalette,
  kOkabeItoColorblindPalette,
  kHighContrastAaaPalette,
  kObsidianClassicPalette,
  kLiquidGlassPalette,
  kFrostedGlassPalette,
  kNeonHackerPalette,
  kKawaiiBlossomPalette,
  kGentleVioletPalette,
  kLilacHazePalette,
  kLilacNightPalette,
  kSageGardenPalette,
  kOceanDepthsPalette,
  kDesertDawnPalette,
  kEmberNoirPalette,
];

class AccessibilityConfig {
  final bool screenReaderOptimized;
  final String verbosity; // concise | standard | detailed
  final bool clockFaceWheelNavigation;
  final bool announceTimeWinding;
  final bool reduceMotion;
  final double largeTextScale;
  final bool alwaysShowAspectPatterns;
  /// 'system' follows the OS contrast setting; 'on' / 'off' override it.
  final String highVisibility;
  /// 'default' (Varela Round), 'system' (the platform's own font) or
  /// 'intel_one_mono'.
  final String readingFont;
  /// Scales every element (icons, buttons, spacing), like the OS display size.
  final double displayScale;
  /// 'system' (the phone's 12/24-hour setting), 'h12' or 'h24'.
  final String clockFormat;
  /// Planet, sign and decan labels that follow the pointer across the wheel.
  /// Off keeps the chart clean and stops accidental hover pop-ups.
  final bool chartHoverTooltips;

  static const highVisibilityValues = ['system', 'on', 'off'];
  static const readingFontValues = ['default', 'system', 'intel_one_mono'];
  static const clockFormatValues = ['system', 'h12', 'h24'];
  static const minDisplayScale = 1.0, maxDisplayScale = 1.6;

  const AccessibilityConfig({
    this.screenReaderOptimized = false,
    this.verbosity = 'standard',
    this.clockFaceWheelNavigation = true,
    this.announceTimeWinding = true,
    this.reduceMotion = false,
    this.largeTextScale = 1.0,
    this.alwaysShowAspectPatterns = false,
    this.highVisibility = 'system',
    this.readingFont = 'default',
    this.displayScale = 1.0,
    this.clockFormat = 'system',
    this.chartHoverTooltips = true,
  });

  factory AccessibilityConfig.fromWire(Map<String, dynamic> j) =>
      AccessibilityConfig(
        screenReaderOptimized: j['screenReaderOptimized'] == true,
        verbosity: (j['verbosity'] as String?) ?? 'standard',
        clockFaceWheelNavigation: j['clockFaceWheelNavigation'] != false,
        announceTimeWinding: j['announceTimeWinding'] != false,
        reduceMotion: j['reduceMotion'] == true,
        largeTextScale:
            ((j['largeTextScale'] as num?)?.toDouble() ?? 1.0).clamp(0.85, 2.0),
        alwaysShowAspectPatterns: j['alwaysShowAspectPatterns'] == true,
        // Stored values are checked against allowlists; anything else falls
        // back to the default.
        highVisibility: highVisibilityValues.contains(j['highVisibility'])
            ? j['highVisibility'] as String
            : 'system',
        readingFont: readingFontValues.contains(j['readingFont'])
            ? j['readingFont'] as String
            : 'default',
        displayScale: ((j['displayScale'] as num?)?.toDouble() ?? 1.0)
            .clamp(minDisplayScale, maxDisplayScale),
        clockFormat: clockFormatValues.contains(j['clockFormat'])
            ? j['clockFormat'] as String
            : 'system',
        chartHoverTooltips: j['chartHoverTooltips'] != false,
      );

  Map<String, dynamic> toWire() => {
        'screenReaderOptimized': screenReaderOptimized,
        'verbosity': verbosity,
        'clockFaceWheelNavigation': clockFaceWheelNavigation,
        'announceTimeWinding': announceTimeWinding,
        'reduceMotion': reduceMotion,
        'largeTextScale': largeTextScale,
        'alwaysShowAspectPatterns': alwaysShowAspectPatterns,
        'highVisibility': highVisibility,
        'readingFont': readingFont,
        'displayScale': displayScale,
        'clockFormat': clockFormat,
        'chartHoverTooltips': chartHoverTooltips,
      };

  AccessibilityConfig copyWith({
    bool? screenReaderOptimized,
    String? verbosity,
    bool? clockFaceWheelNavigation,
    bool? announceTimeWinding,
    bool? reduceMotion,
    double? largeTextScale,
    bool? alwaysShowAspectPatterns,
    String? highVisibility,
    String? readingFont,
    double? displayScale,
    String? clockFormat,
    bool? chartHoverTooltips,
  }) =>
      AccessibilityConfig(
        screenReaderOptimized:
            screenReaderOptimized ?? this.screenReaderOptimized,
        verbosity: verbosity ?? this.verbosity,
        clockFaceWheelNavigation:
            clockFaceWheelNavigation ?? this.clockFaceWheelNavigation,
        announceTimeWinding: announceTimeWinding ?? this.announceTimeWinding,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        largeTextScale: largeTextScale ?? this.largeTextScale,
        alwaysShowAspectPatterns:
            alwaysShowAspectPatterns ?? this.alwaysShowAspectPatterns,
        highVisibility: highVisibility ?? this.highVisibility,
        readingFont: readingFont ?? this.readingFont,
        displayScale: displayScale ?? this.displayScale,
        clockFormat: clockFormat ?? this.clockFormat,
        chartHoverTooltips: chartHoverTooltips ?? this.chartHoverTooltips,
      );
}

/// The palette with high visibility applied: flat surfaces instead of glass,
/// muted text lifted to at least 7:1 contrast where the palette allows,
/// stronger borders, and dash patterns so aspects never rely on colour alone.
ParabolaThemePalette highVisibilityPalette(ParabolaThemePalette p) {
  Color lift(Color c, double target) {
    for (final t in const [0.0, 0.25, 0.5, 0.75]) {
      final x = Color.lerp(c, p.text, t)!;
      if (ThemeContrastSummary.contrastRatio(x, p.surface) >= target &&
          ThemeContrastSummary.contrastRatio(x, p.background) >= target) {
        return x;
      }
    }
    return p.text;
  }

  return p.copyWith(
    surfaceStyle: p.surfaceStyle == 'hacker_terminal'
        ? p.surfaceStyle
        : 'flat_high_contrast',
    textMuted: lift(p.textMuted, 7.0),
    border: lift(p.border, 4.5),
    useAspectDashPatterns: true,
  );
}

class ThemeContrastSummary {
  final String themeId;
  final double textOnBackground;
  final double textOnSurface;
  final double mutedOnSurface;
  final double primaryOnSurface;
  final bool wcagAaNormal;
  final bool wcagAaaNormal;
  final List<String> warnings;

  const ThemeContrastSummary({
    required this.themeId,
    required this.textOnBackground,
    required this.textOnSurface,
    required this.mutedOnSurface,
    required this.primaryOnSurface,
    required this.wcagAaNormal,
    required this.wcagAaaNormal,
    required this.warnings,
  });

  static double _chanLum(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static double _lum(Color col) =>
      0.2126 * _chanLum(col.r) +
      0.7152 * _chanLum(col.g) +
      0.0722 * _chanLum(col.b);

  static double contrastRatio(Color fg, Color bg) {
    final comp = Color.alphaBlend(fg, bg);
    final l1 = _lum(comp);
    final l2 = _lum(bg);
    final hi = math.max(l1, l2);
    final lo = math.min(l1, l2);
    return ((hi + 0.05) / (lo + 0.05) * 100.0).round() / 100.0;
  }

  factory ThemeContrastSummary.computeLocal(ParabolaThemePalette p) {
    final tBg = contrastRatio(p.text, p.background);
    final tSf = contrastRatio(p.text, p.surface);
    final mSf = contrastRatio(p.textMuted, p.surface);
    final pSf = contrastRatio(p.primary, p.surface);
    final w = <String>[];
    if (tBg < 4.5) w.add('Body text vs background ($tBg:1) below AA 4.5:1');
    if (tSf < 4.5) w.add('Body text vs surface ($tSf:1) below AA 4.5:1');
    if (mSf < 4.5) w.add('Muted text vs surface ($mSf:1) below AA 4.5:1');
    if (pSf < 3.0) w.add('Primary vs surface ($pSf:1) below UI 3.0:1');
    return ThemeContrastSummary(
      themeId: p.id,
      textOnBackground: tBg,
      textOnSurface: tSf,
      mutedOnSurface: mSf,
      primaryOnSurface: pSf,
      wcagAaNormal: tBg >= 4.5 && tSf >= 4.5 && mSf >= 4.5,
      wcagAaaNormal: tBg >= 7.0 && tSf >= 7.0 && mSf >= 7.0,
      warnings: w,
    );
  }

  factory ThemeContrastSummary.fromWire(Map<String, dynamic> j) =>
      ThemeContrastSummary(
        themeId: (j['themeId'] as String?) ?? '',
        textOnBackground: (j['textOnBackground'] as num?)?.toDouble() ?? 15.0,
        textOnSurface: (j['textOnSurface'] as num?)?.toDouble() ?? 14.0,
        mutedOnSurface: (j['mutedOnSurface'] as num?)?.toDouble() ?? 5.0,
        primaryOnSurface: (j['primaryOnSurface'] as num?)?.toDouble() ?? 4.5,
        wcagAaNormal: j['wcagAaNormal'] != false,
        wcagAaaNormal: j['wcagAaaNormal'] == true,
        warnings: ((j['warnings'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

/// Every built-in lens. Used as the catalog when "all lenses" is on; this is
/// deliberately *not* the default selection any more.
const List<String> kDefaultKnowledgeLenses = <String>[
  'astronomy',
  'hellenistic',
  'medieval',
  'vedic',
  'modern',
  'uranian',
  'mundane',
  'personal',
];

/// The lenses a brand-new vault starts on: the app's "Modern" lens preset
/// (observational astronomy plus the modern, Uranian, mundane and personal
/// layers). Hellenistic, Medieval and Vedic stay one switch away in the lens
/// sheet. Mirrors `default_enabled_lenses()` in the Rust store.
const List<String> kModernLensSuite = <String>[
  'astronomy',
  'modern',
  'uranian',
  'mundane',
  'personal',
];

class KnowledgeLensConfig {
  final bool showAllLenses;
  final List<String> enabledLenses;

  const KnowledgeLensConfig({
    this.showAllLenses = false,
    this.enabledLenses = kModernLensSuite,
  });

  bool isLensActive(String lensId) {
    if (showAllLenses) return true;
    final norm = lensId.trim().toLowerCase();
    return enabledLenses.any((e) => e.toLowerCase() == norm);
  }

  factory KnowledgeLensConfig.fromWire(Map<String, dynamic> j) {
    final hasList = j['enabledLenses'] is List;
    final raw = (j['enabledLenses'] as List?) ?? const [];
    final parsed = <String>[];
    for (final item in raw) {
      final s = item.toString().trim().toLowerCase();
      if (s.isNotEmpty && !parsed.contains(s)) parsed.add(s);
    }
    final showAll = j['showAllLenses'] != false;
    return KnowledgeLensConfig(
      showAllLenses: showAll,
      // An explicit empty list is a real "show nothing" state; only a payload
      // that never carried a list falls back to the defaults.
      enabledLenses: hasList
          ? parsed
          : (showAll ? kDefaultKnowledgeLenses : kModernLensSuite),
    );
  }

  Map<String, dynamic> toWire() => {
        'showAllLenses': showAllLenses,
        'enabledLenses': enabledLenses,
      };

  KnowledgeLensConfig copyWith({
    bool? showAllLenses,
    List<String>? enabledLenses,
  }) =>
      KnowledgeLensConfig(
        showAllLenses: showAllLenses ?? this.showAllLenses,
        enabledLenses: enabledLenses ?? this.enabledLenses,
      );
}

const List<String> kAllTimelineActivityLenses = <String>[
  'transits',
  'zr_spirit',
  'zr_fortune',
  'progressions',
  'solar_arc',
  'profections',
];

const List<String> kDefaultTimelineActivityLenses = <String>['transits'];

class ChartWallpaperPreset {
  final String id;
  final String title;
  final String subtitle;
  final String? assetPath;
  final List<Color> gradientColors;

  const ChartWallpaperPreset({
    required this.id,
    required this.title,
    required this.subtitle,
    this.assetPath,
    required this.gradientColors,
  });
}

const List<ChartWallpaperPreset> kChartWallpaperPresets = [
  ChartWallpaperPreset(
    id: 'none',
    title: 'Clean Canvas',
    subtitle: 'Theme background',
    gradientColors: [Color(0xFF1C1C1E), Color(0xFF0B0C0F)],
  ),
  ChartWallpaperPreset(
    id: 'deep_sky',
    title: 'Deep Sky',
    subtitle: 'NASA JWST field',
    assetPath: 'assets/knowledge/nasa/deep_sky.jpg',
    gradientColors: [Color(0xFF0B1021), Color(0xFF1E294D)],
  ),
  ChartWallpaperPreset(
    id: 'galactic_center',
    title: 'Galactic Core',
    subtitle: 'Sagittarius A*',
    assetPath: 'assets/knowledge/nasa/galactic_center.jpg',
    gradientColors: [Color(0xFF1F122B), Color(0xFF0F2038)],
  ),
  ChartWallpaperPreset(
    id: 'lunar_eclipse',
    title: 'Blood Moon',
    subtitle: 'NASA Lunar Umbra',
    assetPath: 'assets/knowledge/nasa/lunar_eclipse.jpg',
    gradientColors: [Color(0xFF2B1012), Color(0xFF12101A)],
  ),
  ChartWallpaperPreset(
    id: 'solar_eclipse',
    title: 'Solar Corona',
    subtitle: 'Totality corona',
    assetPath: 'assets/knowledge/nasa/solar_eclipse.jpg',
    gradientColors: [Color(0xFF0D1422), Color(0xFF23304A)],
  ),
  ChartWallpaperPreset(
    id: 'saturn',
    title: 'Saturn Rings',
    subtitle: 'Cassini backlit',
    assetPath: 'assets/knowledge/nasa/saturn.jpg',
    gradientColors: [Color(0xFF261E14), Color(0xFF121418)],
  ),
  ChartWallpaperPreset(
    id: 'earth_orbit',
    title: 'Earth Orbit',
    subtitle: 'DSCOVR EPIC',
    assetPath: 'assets/knowledge/nasa/earth.jpg',
    gradientColors: [Color(0xFF0D253F), Color(0xFF0B101B)],
  ),
  // Night skies seen from Earth: U.S. federal (NPS/USFWS) public-domain photos.
  // Provenance: assets/licenses/wallpapers.txt.
  ChartWallpaperPreset(
    id: 'desert_joshua_tree',
    title: 'Desert Milky Way',
    subtitle: 'Joshua Tree NP',
    assetPath: 'assets/wallpapers/desert_joshua_tree.jpg',
    gradientColors: [Color(0xFF0A0D16), Color(0xFF1B2133)],
  ),
  ChartWallpaperPreset(
    id: 'canyon_grand_canyon',
    title: 'Canyon Rim',
    subtitle: 'Grand Canyon NP',
    assetPath: 'assets/wallpapers/canyon_grand_canyon.jpg',
    gradientColors: [Color(0xFF151520), Color(0xFF2A2630)],
  ),
  ChartWallpaperPreset(
    id: 'star_trails_arches',
    title: 'Star Trails',
    subtitle: 'Arches NP',
    assetPath: 'assets/wallpapers/star_trails_arches.jpg',
    gradientColors: [Color(0xFF111827), Color(0xFF3A1E14)],
  ),
  ChartWallpaperPreset(
    id: 'lake_mcdonald',
    title: 'Lake Night',
    subtitle: 'Glacier NP',
    assetPath: 'assets/wallpapers/lake_mcdonald.jpg',
    gradientColors: [Color(0xFF070B18), Color(0xFF16213A)],
  ),
  ChartWallpaperPreset(
    id: 'prairie_glacier',
    title: 'Prairie Galaxy',
    subtitle: 'Big Prairie, Glacier NP',
    assetPath: 'assets/wallpapers/prairie_glacier.jpg',
    gradientColors: [Color(0xFF0C1014), Color(0xFF1F2A22)],
  ),
  ChartWallpaperPreset(
    id: 'moonset_yellowstone',
    title: 'Moonset',
    subtitle: 'Yellowstone NP',
    assetPath: 'assets/wallpapers/moonset_yellowstone.jpg',
    gradientColors: [Color(0xFF16324A), Color(0xFF2B3A22)],
  ),
  ChartWallpaperPreset(
    id: 'aurora_moon_glacier_bay',
    title: 'Aurora & Moon',
    subtitle: 'Glacier Bay NP',
    assetPath: 'assets/wallpapers/aurora_moon_glacier_bay.jpg',
    gradientColors: [Color(0xFF07160F), Color(0xFF1C3A26)],
  ),
  ChartWallpaperPreset(
    id: 'aurora_boreal_forest',
    title: 'Boreal Aurora',
    subtitle: 'Koyukuk NWR, Alaska',
    assetPath: 'assets/wallpapers/aurora_boreal_forest.jpg',
    gradientColors: [Color(0xFF0A1A14), Color(0xFF2A1030)],
  ),
  ChartWallpaperPreset(
    id: 'midnight_aurora',
    title: 'Cupertino Twilight',
    subtitle: 'Ambient gradient',
    gradientColors: [Color(0xFF0B1528), Color(0xFF183654), Color(0xFF261C47)],
  ),
];

class ChartWallpaperItem {
  final String id;
  final String path;
  final String? label;

  const ChartWallpaperItem({required this.id, required this.path, this.label});

  static ChartWallpaperItem? tryFromWire(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final path = raw['path'];
    if (id is! String || id.trim().isEmpty) return null;
    if (path is! String || path.trim().isEmpty) return null;
    final label = raw['label'];
    return ChartWallpaperItem(
      id: id,
      path: path,
      label: label is String ? label : null,
    );
  }

  Map<String, dynamic> toWire() => {
        'id': id,
        'path': path,
        if (label != null) 'label': label,
      };

  @override
  bool operator ==(Object other) =>
      other is ChartWallpaperItem &&
      other.id == id &&
      other.path == path &&
      other.label == label;

  @override
  int get hashCode => Object.hash(id, path, label);
}

class ChartAppearanceConfig {
  final String wallpaperKind; // "none" | "preset" | "custom_file"
  final String wallpaperPresetId; // "none" | "deep_sky" | ...
  final String? customWallpaperPath;
  final List<ChartWallpaperItem> customWallpapers;
  final double wallpaperDim;
  final bool wheelFrostedGlass;
  final double wheelBlurSigma;
  final double wheelGlassOpacity;
  final GlyphStyleConfig glyphs;

  /// Colours set over the theme's, keyed by [kChartColorKeys], as "#RRGGBB".
  final Map<String, String> chartColors;

  /// Multiplies the width of aspect lines on the wheel (0.5–2.5).
  final double aspectLineScale;

  const ChartAppearanceConfig({
    this.wallpaperKind = 'none',
    this.wallpaperPresetId = 'none',
    this.customWallpaperPath,
    this.customWallpapers = const [],
    this.wallpaperDim = 0.35,
    this.wheelFrostedGlass = false,
    this.wheelBlurSigma = 14.0,
    this.wheelGlassOpacity = 0.35,
    this.glyphs = const GlyphStyleConfig(),
    this.chartColors = const {},
    this.aspectLineScale = 1.0,
  });

  bool get hasWallpaper =>
      (wallpaperKind == 'preset' && wallpaperPresetId != 'none') ||
      (wallpaperKind == 'custom_file' &&
          customWallpaperPath != null &&
          customWallpaperPath!.trim().isNotEmpty);

  String? get resolvedPresetAsset {
    if (wallpaperKind != 'preset') return null;
    for (final p in kChartWallpaperPresets) {
      if (p.id == wallpaperPresetId) return p.assetPath;
    }
    return null;
  }


  factory ChartAppearanceConfig.fromWire(Map<String, dynamic> j) {
    final rawWallpapers = j['customWallpapers'];
    final wallpapers = rawWallpapers is List
        ? rawWallpapers
            .map(ChartWallpaperItem.tryFromWire)
            .whereType<ChartWallpaperItem>()
            .toList(growable: false)
        : const <ChartWallpaperItem>[];
    return ChartAppearanceConfig(
      wallpaperKind: (j['wallpaperKind'] as String?) ?? 'none',
      wallpaperPresetId: (j['wallpaperPresetId'] as String?) ?? 'none',
      customWallpaperPath: j['customWallpaperPath'] as String?,
      customWallpapers: wallpapers,
      wallpaperDim:
          ((j['wallpaperDim'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 0.85),
      wheelFrostedGlass: j['wheelFrostedGlass'] == true,
      wheelBlurSigma:
          ((j['wheelBlurSigma'] as num?)?.toDouble() ?? 14.0).clamp(0.0, 28.0),
      wheelGlassOpacity: ((j['wheelGlassOpacity'] as num?)?.toDouble() ?? 0.35)
          .clamp(0.25, 0.96),
      glyphs: GlyphStyleConfig.fromWire(j['glyphs']),
      chartColors: {
        if (j['chartColors'] is Map)
          for (final e in (j['chartColors'] as Map).entries)
            if (kChartColorKeys.contains(e.key) && e.value is String) e.key as String: e.value as String,
      },
      aspectLineScale:
          ((j['aspectLineScale'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.5),
    );
  }

  Map<String, dynamic> toWire() => {
        'wallpaperKind': wallpaperKind,
        'wallpaperPresetId': wallpaperPresetId,
        if (customWallpaperPath != null)
          'customWallpaperPath': customWallpaperPath,
        'customWallpapers':
            customWallpapers.map((w) => w.toWire()).toList(growable: false),
        'wallpaperDim': wallpaperDim,
        'wheelFrostedGlass': wheelFrostedGlass,
        'wheelBlurSigma': wheelBlurSigma,
        'wheelGlassOpacity': wheelGlassOpacity,
        'glyphs': glyphs.toWire(),
        if (chartColors.isNotEmpty) 'chartColors': chartColors,
        'aspectLineScale': aspectLineScale,
      };

  ChartAppearanceConfig copyWith({
    String? wallpaperKind,
    String? wallpaperPresetId,
    String? customWallpaperPath,
    bool clearCustomWallpaper = false,
    List<ChartWallpaperItem>? customWallpapers,
    double? wallpaperDim,
    bool? wheelFrostedGlass,
    double? wheelBlurSigma,
    double? wheelGlassOpacity,
    GlyphStyleConfig? glyphs,
    Map<String, String>? chartColors,
    double? aspectLineScale,
  }) =>
      ChartAppearanceConfig(
        wallpaperKind: wallpaperKind ?? this.wallpaperKind,
        wallpaperPresetId: wallpaperPresetId ?? this.wallpaperPresetId,
        customWallpaperPath: clearCustomWallpaper
            ? null
            : (customWallpaperPath ?? this.customWallpaperPath),
        customWallpapers: customWallpapers ?? this.customWallpapers,
        wallpaperDim: wallpaperDim ?? this.wallpaperDim,
        wheelFrostedGlass: wheelFrostedGlass ?? this.wheelFrostedGlass,
        wheelBlurSigma: wheelBlurSigma ?? this.wheelBlurSigma,
        wheelGlassOpacity: wheelGlassOpacity ?? this.wheelGlassOpacity,
        glyphs: glyphs ?? this.glyphs,
        chartColors: chartColors ?? this.chartColors,
        aspectLineScale: aspectLineScale ?? this.aspectLineScale,
      );
}

/// Chart colours a person can set over the theme's (same keys as the core's CHART_COLOR_KEYS).
const List<String> kChartColorKeys = [
  'fire', 'earth', 'air', 'water',
  'conjunction', 'opposition', 'trine', 'square', 'sextile', 'quincunx',
];

/// The settings' const default; equals the core's default body set ([kPlanetIds]).
const List<int> kDefaultChartBodyIds = <int>[
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15,
];

/// House systems from the core's SystemCatalog.
List<({String code, String label})> get kBuiltinHouseSystems => [
      for (final h in systemCatalog()?['houseSystems'] as List? ?? const [])
        (code: h['code'] as String, label: h['label'] as String),
    ];

/// Ayanamsas from the core's SystemCatalog.
List<({int id, String label})> get kBuiltinAyanamsas => [
      for (final a in systemCatalog()?['ayanamsas'] as List? ?? const [])
        (id: (a['id'] as num).toInt(), label: a['label'] as String),
    ];

const List<({String id, String label, String subtitle})> kBuiltinSiderealPresets = [
  (
    id: 'swiss_eph_default',
    label: 'Reference Default',
    subtitle: 'Vondrák 2011 + IAU 2000B',
  ),
  (
    id: 'modern_iau_2006a',
    label: 'Modern IAU 2006A',
    subtitle: 'IAU 2006 + IAU 2000A consistent ecliptic',
  ),
  (
    id: 'deep_time_vondrak_2011',
    label: 'Deep-Time Vondrák',
    subtitle: 'IAU 2000A across ±200 millennia',
  ),
  (
    id: 'fixed_j2000_ecliptic',
    label: 'Fixed J2000 Ecliptic',
    subtitle: 'Precession-corrected J2000 projection',
  ),
  (
    id: 'fixed_b1950_ecliptic',
    label: 'Fixed B1950 Ecliptic',
    subtitle: 'Besselian 1950 reference ecliptic',
  ),
  (
    id: 'solar_system_invariable_plane',
    label: 'Invariable Plane',
    subtitle: 'Solar-System angular momentum plane',
  ),
  (
    id: 'star_locked_spica',
    label: 'Star-Locked Spica',
    subtitle: 'True 3D Spica at 0° Libra via ICRS',
  ),
  (
    id: 'star_locked_galactic_center',
    label: 'Star-Locked Galactic Center',
    subtitle: 'Sgr A* anchored at 0° Sagittarius',
  ),
];

class ChartOverlayPreferencesConfig {
  final bool antisciaMirrors;
  final bool contraAntisciaMirrors;
  final bool fixedStarGlyphs;
  final bool boundsTermsRing;
  final bool nakshatraRing;
  final bool specialLagnas;
  final bool arudhaPadas;
  final bool almutenHighlight;

  const ChartOverlayPreferencesConfig({
    this.antisciaMirrors = false,
    this.contraAntisciaMirrors = false,
    this.fixedStarGlyphs = false,
    this.boundsTermsRing = false,
    this.nakshatraRing = false,
    this.specialLagnas = false,
    this.arudhaPadas = false,
    this.almutenHighlight = false,
  });

  factory ChartOverlayPreferencesConfig.fromWire(Map<String, dynamic> j) =>
      ChartOverlayPreferencesConfig(
        antisciaMirrors: j['antisciaMirrors'] == true,
        contraAntisciaMirrors: j['contraAntisciaMirrors'] == true,
        fixedStarGlyphs: j['fixedStarGlyphs'] == true,
        boundsTermsRing: j['boundsTermsRing'] == true,
        nakshatraRing: j['nakshatraRing'] == true,
        specialLagnas: j['specialLagnas'] == true,
        arudhaPadas: j['arudhaPadas'] == true,
        almutenHighlight: j['almutenHighlight'] == true,
      );

  Map<String, dynamic> toWire() => {
        'antisciaMirrors': antisciaMirrors,
        'contraAntisciaMirrors': contraAntisciaMirrors,
        'fixedStarGlyphs': fixedStarGlyphs,
        'boundsTermsRing': boundsTermsRing,
        'nakshatraRing': nakshatraRing,
        'specialLagnas': specialLagnas,
        'arudhaPadas': arudhaPadas,
        'almutenHighlight': almutenHighlight,
      };

  ChartOverlayPreferencesConfig copyWith({
    bool? antisciaMirrors,
    bool? contraAntisciaMirrors,
    bool? fixedStarGlyphs,
    bool? boundsTermsRing,
    bool? nakshatraRing,
    bool? specialLagnas,
    bool? arudhaPadas,
    bool? almutenHighlight,
  }) =>
      ChartOverlayPreferencesConfig(
        antisciaMirrors: antisciaMirrors ?? this.antisciaMirrors,
        contraAntisciaMirrors:
            contraAntisciaMirrors ?? this.contraAntisciaMirrors,
        fixedStarGlyphs: fixedStarGlyphs ?? this.fixedStarGlyphs,
        boundsTermsRing: boundsTermsRing ?? this.boundsTermsRing,
        nakshatraRing: nakshatraRing ?? this.nakshatraRing,
        specialLagnas: specialLagnas ?? this.specialLagnas,
        arudhaPadas: arudhaPadas ?? this.arudhaPadas,
        almutenHighlight: almutenHighlight ?? this.almutenHighlight,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartOverlayPreferencesConfig &&
          other.antisciaMirrors == antisciaMirrors &&
          other.contraAntisciaMirrors == contraAntisciaMirrors &&
          other.fixedStarGlyphs == fixedStarGlyphs &&
          other.boundsTermsRing == boundsTermsRing &&
          other.nakshatraRing == nakshatraRing &&
          other.specialLagnas == specialLagnas &&
          other.arudhaPadas == arudhaPadas &&
          other.almutenHighlight == almutenHighlight;

  @override
  int get hashCode => Object.hash(
        antisciaMirrors,
        contraAntisciaMirrors,
        fixedStarGlyphs,
        boundsTermsRing,
        nakshatraRing,
        specialLagnas,
        arudhaPadas,
        almutenHighlight,
      );
}

class PinnedFeatureRefConfig {
  final String id;
  final String kind;
  final String? label;
  final String? targetArg;

  const PinnedFeatureRefConfig({
    required this.id,
    this.kind = 'observatory_page',
    this.label,
    this.targetArg,
  });

  factory PinnedFeatureRefConfig.fromWire(Map<String, dynamic> j) =>
      PinnedFeatureRefConfig(
        id: ((j['id'] as String?) ?? '').trim(),
        kind: ((j['kind'] as String?) ?? 'observatory_page').trim(),
        label: (j['label'] as String?)?.trim(),
        targetArg: (j['targetArg'] as String?)?.trim(),
      );

  Map<String, dynamic> toWire() => {
        'id': id,
        'kind': kind,
        if (label != null && label!.isNotEmpty) 'label': label,
        if (targetArg != null && targetArg!.isNotEmpty) 'targetArg': targetArg,
      };
}

class DefaultChartSettingsConfig {
  final String houseSystem;
  final String zodiacMode; // tropical | sidereal | draconic | custom_offset | actual_sky
  final int? siderealAyanamsa;
  final String siderealPreset;
  final double customZodiacOffsetDeg;

  final String coordinateCenter; // geocentric | topocentric | heliocentric | barycentric
  final double observerElevationM;
  final String positionMode; // apparent | true_geometric | astrometric
  final String planeMode; // ecliptic | equatorial_ra
  final bool nutationEnabled;
  final int harmonicNumber; // 1..=360
  final bool parallaxMoonCorrection;

  final String bodyPreset; // standard | classical_7 | modern_full | uranian_tnp | maximalist | custom
  final List<int> defaultBodyIds;

  /// Midpoints (virtual body IDs) added on top of any body preset.
  final List<int> midpointBodyIds;
  final String nodeType; // true | mean
  final bool includeSouthNode;
  final String lilithType; // none | mean | true_osculating | interpolated
  final bool includeMajorAsteroids;
  final bool includePholus;
  final bool includeWhiteMoonSelena;
  final bool includeUranianTnps;

  final String aspectSet; // standard | ptolemaic | modern_minor | kepler_harmonic | whole_sign | uranian_hard
  final String orbProfile; // standard | tight | wide | luminary_boost | moiety_classical | hellenistic_3deg | uranian_1_5deg | custom
  final double orbScale;
  final bool applyingOnlyAspects;
  final bool includeDeclinationAspects;
  final double declinationOrbDeg;

  final String lotPolarityMode; // day_night | always_day | always_night
  final String sectDayBoundary; // horizon | twilight_civil | whole_sign_above
  final String dignityTradition; // traditional | modern | both
  final bool allowModernMasterOfNativity;
  final String firdariaNightRule; // abu_mashar | bonatti

  final String wheelOrientation; // asc_left | aries_left | mc_top | asc_top | south_up | custom
  final double wheelRotationOffsetDeg;
  final String wheelDirection; // counterclockwise | clockwise
  final String chartStyle; // western_wheel | vedic_north | vedic_south | actual_sky
  final String dashaSystem; // vimshottari | yogini
  final String dashaYearBasis; // tropical_365_2422 | julian_365_25 | sidereal_365_2564 | savana_360
  final String vedicPlanetLabelStyle; // vedic_abbr | western_glyphs | both
  final bool showNakshatrasDefault;
  final String lunarMansions; // off | equal | stars
  final bool showAspectsDefault;
  final bool showLotsDefault;
  final bool showTransitsDefault;
  final bool showDegreeIndicatorsDefault;
  final String degreeLabelPrecision; // deg_min | deg_only | deg_sign_min | decimal
  final String zodiacRingStyle; // standard | element_tint | decans | bounds_egyptian
  final double planetGlyphSpreadDeg;
  final bool showRetrogradeBadge;
  final bool showOobBadge;
  final bool showKarakaBadges;
  final bool karakaEight; // rank Rahu too: the eight-karaka scheme

  final String defaultTimePrecision; // EXACT | NOON | SUNRISE | UNKNOWN
  final String defaultTimelineSpan; // rolling_1y | rolling_5y | rolling_10y | life_120y

  final bool showArabicPartsDefault;
  final List<String> pinnedArabicPartIds;
  final bool showFixedStarsDefault;
  final String fixedStarCatalog; // royal_4 | behenian_15 | royal_behenian | major_30 | all
  final double fixedStarOrbDeg;
  final bool fixedStarConjunctionsOnly;
  final List<String> pinnedFixedStarIds;
  final bool showAsteroidsOverlayDefault;
  final String asteroidCatalogTier; // goddess_4 | classic_16 | extended_50 | all_300
  final double asteroidOrbDeg;
  final bool asteroidConjunctionsOnly;
  final List<int> pinnedAsteroidIds;
  final List<int> promotedAsteroidBodyIds;
  final String vargaDivision; // D1..D150
  final VargaConventionsConfig vargaConventions;
  final ChartOverlayPreferencesConfig chartOverlays;

  const DefaultChartSettingsConfig({
    this.houseSystem = 'W',
    this.zodiacMode = 'tropical',
    this.siderealAyanamsa = 1,
    this.siderealPreset = 'swiss_eph_default',
    this.customZodiacOffsetDeg = 0.0,
    this.coordinateCenter = 'geocentric',
    this.observerElevationM = 0.0,
    this.positionMode = 'apparent',
    this.planeMode = 'ecliptic',
    this.nutationEnabled = true,
    this.harmonicNumber = 1,
    this.parallaxMoonCorrection = false,
    this.bodyPreset = 'standard',
    this.defaultBodyIds = kDefaultChartBodyIds,
    this.midpointBodyIds = const [],
    this.nodeType = 'true',
    this.includeSouthNode = false,
    this.lilithType = 'none',
    this.includeMajorAsteroids = false,
    this.includePholus = false,
    this.includeWhiteMoonSelena = false,
    this.includeUranianTnps = false,
    this.aspectSet = 'standard',
    this.orbProfile = 'standard',
    this.orbScale = 1.0,
    this.applyingOnlyAspects = false,
    this.includeDeclinationAspects = false,
    this.declinationOrbDeg = 1.2,
    this.lotPolarityMode = 'day_night',
    this.sectDayBoundary = 'horizon',
    this.dignityTradition = 'traditional',
    this.allowModernMasterOfNativity = false,
    this.firdariaNightRule = 'abu_mashar',
    this.wheelOrientation = 'asc_left',
    this.wheelRotationOffsetDeg = 0.0,
    this.wheelDirection = 'counterclockwise',
    this.chartStyle = 'western_wheel',
    this.dashaSystem = 'vimshottari',
    this.dashaYearBasis = 'tropical_365_2422',
    this.vedicPlanetLabelStyle = 'vedic_abbr',
    this.showNakshatrasDefault = false,
    this.lunarMansions = 'off',
    this.showAspectsDefault = true,
    this.showLotsDefault = true,
    this.showTransitsDefault = false,
    this.showDegreeIndicatorsDefault = true,
    this.degreeLabelPrecision = 'deg_min',
    this.zodiacRingStyle = 'standard',
    this.planetGlyphSpreadDeg = 9.5,
    this.showRetrogradeBadge = true,
    this.showOobBadge = true,
    this.showKarakaBadges = false,
    this.karakaEight = false,
    this.defaultTimePrecision = 'EXACT',
    this.defaultTimelineSpan = 'rolling_5y',
    this.showArabicPartsDefault = false,
    this.pinnedArabicPartIds = const [],
    this.showFixedStarsDefault = true,
    this.fixedStarCatalog = 'royal_behenian',
    this.fixedStarOrbDeg = 1.5,
    this.fixedStarConjunctionsOnly = true,
    this.pinnedFixedStarIds = const [],
    this.showAsteroidsOverlayDefault = false,
    this.asteroidCatalogTier = 'goddess_4',
    this.asteroidOrbDeg = 1.5,
    this.asteroidConjunctionsOnly = true,
    this.pinnedAsteroidIds = const [],
    this.promotedAsteroidBodyIds = const [],
    this.vargaDivision = 'D1',
    this.vargaConventions = const VargaConventionsConfig(),
    this.chartOverlays = const ChartOverlayPreferencesConfig(),
  });

  int? get effectiveSiderealAyanamsa =>
      zodiacMode == 'sidereal' ? (siderealAyanamsa ?? 1) : null;

  static String houseSystemLabel(String code) {
    final upper = code.trim().toUpperCase();
    for (final h in kBuiltinHouseSystems) {
      if (h.code == upper) return h.label;
    }
    return upper.isEmpty ? 'Whole Sign' : upper;
  }

  String get zodiacLabel {
    switch (zodiacMode) {
      case 'sidereal':
        final ay = kBuiltinAyanamsas
            .where((a) => a.id == (siderealAyanamsa ?? 1))
            .firstOrNull;
        return 'Sidereal (${ay?.label ?? "Lahiri"})';
      case 'draconic':
        return 'Draconic';
      case 'custom_offset':
        return 'Offset (${customZodiacOffsetDeg.toStringAsFixed(1)}°)';
      case 'actual_sky':
        return 'Actual sky';
      default:
        return 'Tropical';
    }
  }

  String summaryLabel() {
    final base = '${houseSystemLabel(houseSystem)} • $zodiacLabel';
    final extras = <String>[
      if (vargaDivision != 'D1') vargaDivision,
      if (chartStyle == 'vedic_north') 'North Indian Square',
      if (chartStyle == 'vedic_south') 'South Indian Square',
      if (showNakshatrasDefault || zodiacRingStyle == 'nakshatras') 'Nakshatras',
      if (lunarMansions != 'off') 'Lunar mansions',
      if (harmonicNumber > 1) 'H$harmonicNumber',
      if (coordinateCenter != 'geocentric') coordinateCenter,
      if (wheelDirection == 'clockwise') 'CW',
    ];
    return extras.isEmpty ? base : '$base • ${extras.join(" • ")}';
  }

  List<int> effectiveBodyIds() {
    final northNode = nodeType == 'mean' ? 10 : 11;
    final List<int> ids = switch (bodyPreset) {
      'classical_7' => <int>[0, 1, 2, 3, 4, 5, 6],
      'modern_full' => <int>[...kPlanetIds, northNode, 13, 17, 18, 19, 20],
      'uranian_tnp' => <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, northNode, 40, 41, 42, 43, 44, 45, 46, 47],
      'maximalist' => <int>[
          0, 1, 2, 3, 4, 5, 6, 7, 8, 9, northNode, -101, 13, 56, 15, 16, 17, 18, 19, 20,
          40, 41, 42, 43, 44, 45, 46, 47,
        ],
      'custom' => List<int>.from(defaultBodyIds),
      _ => List<int>.from(kPlanetIds),
    };
    void pushUnique(int id) {
      if (!ids.contains(id)) ids.add(id);
    }
    for (var i = 0; i < ids.length; i++) {
      if (nodeType == 'mean' && ids[i] == 11) ids[i] = 10;
      if (nodeType != 'mean' && ids[i] == 10) ids[i] = 11;
    }
    midpointBodyIds.forEach(pushUnique);
    if (includeSouthNode) {
      pushUnique(northNode);
      pushUnique(-101);
    }
    if (lilithType == 'mean') pushUnique(12);
    if (lilithType == 'true_osculating') pushUnique(13);
    if (lilithType == 'interpolated') pushUnique(21);
    if (includeMajorAsteroids) {
      for (final a in const [17, 18, 19, 20]) {
        pushUnique(a);
      }
    }
    if (includePholus) pushUnique(16);
    if (includeWhiteMoonSelena) pushUnique(56);
    if (includeUranianTnps) {
      for (final t in const [40, 41, 42, 43, 44, 45, 46, 47]) {
        pushUnique(t);
      }
    }
    for (final aid in promotedAsteroidBodyIds) {
      pushUnique(aid);
    }
    return ids.isEmpty ? List<int>.from(kPlanetIds) : ids;
  }

  factory DefaultChartSettingsConfig.fromWire(Map<String, dynamic> j) {
    final rawBodies = (j['defaultBodyIds'] as List?) ?? const [];
    final bodyList = rawBodies.map((e) => (e as num).toInt()).toList();
    return DefaultChartSettingsConfig(
      houseSystem: (j['houseSystem'] as String?) ?? 'W',
      zodiacMode: (j['zodiacMode'] as String?) ?? 'tropical',
      siderealAyanamsa: (j['siderealAyanamsa'] as num?)?.toInt() ?? 1,
      siderealPreset: (j['siderealPreset'] as String?) ?? 'swiss_eph_default',
      customZodiacOffsetDeg:
          ((j['customZodiacOffsetDeg'] as num?)?.toDouble() ?? 0.0)
              .clamp(-180.0, 180.0),
      coordinateCenter: (j['coordinateCenter'] as String?) ?? 'geocentric',
      observerElevationM:
          ((j['observerElevationM'] as num?)?.toDouble() ?? 0.0)
              .clamp(-500.0, 10000.0),
      positionMode: (j['positionMode'] as String?) ?? 'apparent',
      planeMode: (j['planeMode'] as String?) ?? 'ecliptic',
      nutationEnabled: j['nutationEnabled'] != false,
      harmonicNumber: ((j['harmonicNumber'] as num?)?.toInt() ?? 1).clamp(1, 360),
      parallaxMoonCorrection: j['parallaxMoonCorrection'] == true,
      bodyPreset: (j['bodyPreset'] as String?) ?? 'standard',
      defaultBodyIds: bodyList.isEmpty ? kDefaultChartBodyIds : bodyList,
      midpointBodyIds: ((j['midpointBodyIds'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      nodeType: (j['nodeType'] as String?) ?? 'true',
      includeSouthNode: j['includeSouthNode'] == true,
      lilithType: (j['lilithType'] as String?) ?? 'none',
      includeMajorAsteroids: j['includeMajorAsteroids'] == true,
      includePholus: j['includePholus'] == true,
      includeWhiteMoonSelena: j['includeWhiteMoonSelena'] == true,
      includeUranianTnps: j['includeUranianTnps'] == true,
      aspectSet: (j['aspectSet'] as String?) ?? 'standard',
      orbProfile: (j['orbProfile'] as String?) ?? 'standard',
      orbScale: ((j['orbScale'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 2.5),
      applyingOnlyAspects: j['applyingOnlyAspects'] == true,
      includeDeclinationAspects: j['includeDeclinationAspects'] == true,
      declinationOrbDeg:
          ((j['declinationOrbDeg'] as num?)?.toDouble() ?? 1.2).clamp(0.2, 3.0),
      lotPolarityMode: (j['lotPolarityMode'] as String?) ?? 'day_night',
      sectDayBoundary: (j['sectDayBoundary'] as String?) ?? 'horizon',
      dignityTradition: (j['dignityTradition'] as String?) ?? 'traditional',
      allowModernMasterOfNativity: j['allowModernMasterOfNativity'] == true,
      firdariaNightRule: (j['firdariaNightRule'] as String?) ?? 'abu_mashar',
      wheelOrientation: (j['wheelOrientation'] as String?) ?? 'asc_left',
      wheelRotationOffsetDeg:
          ((j['wheelRotationOffsetDeg'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, 359.0),
      wheelDirection: (j['wheelDirection'] as String?) ?? 'counterclockwise',
      chartStyle: switch (j['chartStyle'] as String?) {
        'vedic_north' => 'vedic_north',
        'vedic_south' => 'vedic_south',
        'actual_sky' => 'actual_sky',
        _ => 'western_wheel',
      },
      dashaSystem: (j['dashaSystem'] as String?) == 'yogini'
          ? 'yogini'
          : 'vimshottari',
      dashaYearBasis: switch (j['dashaYearBasis'] as String?) {
        'julian_365_25' => 'julian_365_25',
        'sidereal_365_2564' => 'sidereal_365_2564',
        'savana_360' => 'savana_360',
        _ => 'tropical_365_2422',
      },
      vedicPlanetLabelStyle: switch (j['vedicPlanetLabelStyle'] as String?) {
        'western_glyphs' => 'western_glyphs',
        'both' => 'both',
        _ => 'vedic_abbr',
      },
      showNakshatrasDefault: j['showNakshatrasDefault'] == true,
      lunarMansions: switch (j['lunarMansions'] as String?) {
        'equal' => 'equal',
        'stars' => 'stars',
        _ => 'off',
      },
      showAspectsDefault: j['showAspectsDefault'] != false,
      showLotsDefault: j['showLotsDefault'] != false,
      showTransitsDefault: j['showTransitsDefault'] == true,
      showDegreeIndicatorsDefault: j['showDegreeIndicatorsDefault'] != false,
      degreeLabelPrecision: (j['degreeLabelPrecision'] as String?) ?? 'deg_min',
      zodiacRingStyle: (j['zodiacRingStyle'] as String?) ?? 'standard',
      planetGlyphSpreadDeg:
          ((j['planetGlyphSpreadDeg'] as num?)?.toDouble() ?? 9.5)
              .clamp(5.0, 16.0),
      showRetrogradeBadge: j['showRetrogradeBadge'] != false,
      showOobBadge: j['showOobBadge'] != false,
      showKarakaBadges: j['showKarakaBadges'] == true,
      karakaEight: j['karakaEight'] == true,
      defaultTimePrecision: (j['defaultTimePrecision'] as String?) ?? 'EXACT',
      defaultTimelineSpan: (j['defaultTimelineSpan'] as String?) ?? 'rolling_5y',
      showArabicPartsDefault: j['showArabicPartsDefault'] == true,
      pinnedArabicPartIds: ((j['pinnedArabicPartIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((s) => s.trim().isNotEmpty)
          .toList(),
      showFixedStarsDefault: j['showFixedStarsDefault'] != false,
      fixedStarCatalog: (j['fixedStarCatalog'] as String?) ?? 'royal_behenian',
      fixedStarOrbDeg:
          ((j['fixedStarOrbDeg'] as num?)?.toDouble() ?? 1.5).clamp(0.5, 3.0),
      fixedStarConjunctionsOnly: j['fixedStarConjunctionsOnly'] != false,
      pinnedFixedStarIds: ((j['pinnedFixedStarIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((s) => s.trim().isNotEmpty)
          .toList(),
      showAsteroidsOverlayDefault: j['showAsteroidsOverlayDefault'] == true,
      asteroidCatalogTier:
          (j['asteroidCatalogTier'] as String?) ?? 'goddess_4',
      asteroidOrbDeg:
          ((j['asteroidOrbDeg'] as num?)?.toDouble() ?? 1.5).clamp(0.25, 5.0),
      asteroidConjunctionsOnly: j['asteroidConjunctionsOnly'] != false,
      pinnedAsteroidIds: ((j['pinnedAsteroidIds'] as List?) ?? const [])
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(),
      promotedAsteroidBodyIds:
          ((j['promotedAsteroidBodyIds'] as List?) ?? const [])
              .whereType<num>()
              .map((e) => e.toInt())
              .toList(),
      vargaDivision: normalizeVargaCode(j['vargaDivision'] as String?),
      vargaConventions: j['vargaConventions'] is Map
          ? VargaConventionsConfig.fromWire(
              (j['vargaConventions'] as Map).cast<String, dynamic>())
          : const VargaConventionsConfig(),
      chartOverlays: j['chartOverlays'] is Map
          ? ChartOverlayPreferencesConfig.fromWire(
              (j['chartOverlays'] as Map).cast<String, dynamic>())
          : const ChartOverlayPreferencesConfig(),
    );
  }

  Map<String, dynamic> toWire() => {
        'houseSystem': houseSystem,
        'zodiacMode': zodiacMode,
        if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
        'siderealPreset': siderealPreset,
        'customZodiacOffsetDeg': customZodiacOffsetDeg,
        'coordinateCenter': coordinateCenter,
        'observerElevationM': observerElevationM,
        'positionMode': positionMode,
        'planeMode': planeMode,
        'nutationEnabled': nutationEnabled,
        'harmonicNumber': harmonicNumber,
        'parallaxMoonCorrection': parallaxMoonCorrection,
        'bodyPreset': bodyPreset,
        'defaultBodyIds': defaultBodyIds,
        'midpointBodyIds': midpointBodyIds,
        'nodeType': nodeType,
        'includeSouthNode': includeSouthNode,
        'lilithType': lilithType,
        'includeMajorAsteroids': includeMajorAsteroids,
        'includePholus': includePholus,
        'includeWhiteMoonSelena': includeWhiteMoonSelena,
        'includeUranianTnps': includeUranianTnps,
        'aspectSet': aspectSet,
        'orbProfile': orbProfile,
        'orbScale': orbScale,
        'applyingOnlyAspects': applyingOnlyAspects,
        'includeDeclinationAspects': includeDeclinationAspects,
        'declinationOrbDeg': declinationOrbDeg,
        'lotPolarityMode': lotPolarityMode,
        'sectDayBoundary': sectDayBoundary,
        'dignityTradition': dignityTradition,
        'allowModernMasterOfNativity': allowModernMasterOfNativity,
        'firdariaNightRule': firdariaNightRule,
        'wheelOrientation': wheelOrientation,
        'wheelRotationOffsetDeg': wheelRotationOffsetDeg,
        'wheelDirection': wheelDirection,
        'chartStyle': chartStyle,
        'dashaSystem': dashaSystem,
        'dashaYearBasis': dashaYearBasis,
        'vedicPlanetLabelStyle': vedicPlanetLabelStyle,
        'showNakshatrasDefault': showNakshatrasDefault,
        'lunarMansions': lunarMansions,
        'showAspectsDefault': showAspectsDefault,
        'showLotsDefault': showLotsDefault,
        'showTransitsDefault': showTransitsDefault,
        'showDegreeIndicatorsDefault': showDegreeIndicatorsDefault,
        'degreeLabelPrecision': degreeLabelPrecision,
        'zodiacRingStyle': zodiacRingStyle,
        'planetGlyphSpreadDeg': planetGlyphSpreadDeg,
        'showRetrogradeBadge': showRetrogradeBadge,
        'showOobBadge': showOobBadge,
        'showKarakaBadges': showKarakaBadges,
        'karakaEight': karakaEight,
        'defaultTimePrecision': defaultTimePrecision,
        'defaultTimelineSpan': defaultTimelineSpan,
        'showArabicPartsDefault': showArabicPartsDefault,
        'pinnedArabicPartIds': pinnedArabicPartIds,
        'showFixedStarsDefault': showFixedStarsDefault,
        'fixedStarCatalog': fixedStarCatalog,
        'fixedStarOrbDeg': fixedStarOrbDeg,
        'fixedStarConjunctionsOnly': fixedStarConjunctionsOnly,
        'pinnedFixedStarIds': pinnedFixedStarIds,
        'showAsteroidsOverlayDefault': showAsteroidsOverlayDefault,
        'asteroidCatalogTier': asteroidCatalogTier,
        'asteroidOrbDeg': asteroidOrbDeg,
        'asteroidConjunctionsOnly': asteroidConjunctionsOnly,
        'pinnedAsteroidIds': pinnedAsteroidIds,
        'promotedAsteroidBodyIds': promotedAsteroidBodyIds,
        'vargaDivision': normalizeVargaCode(vargaDivision),
        'vargaConventions': vargaConventions.toWire(),
        'chartOverlays': chartOverlays.toWire(),
      };

  DefaultChartSettingsConfig copyWith({
    String? houseSystem,
    String? zodiacMode,
    int? siderealAyanamsa,
    String? siderealPreset,
    double? customZodiacOffsetDeg,
    String? coordinateCenter,
    double? observerElevationM,
    String? positionMode,
    String? planeMode,
    bool? nutationEnabled,
    int? harmonicNumber,
    bool? parallaxMoonCorrection,
    String? bodyPreset,
    List<int>? defaultBodyIds,
    List<int>? midpointBodyIds,
    String? nodeType,
    bool? includeSouthNode,
    String? lilithType,
    bool? includeMajorAsteroids,
    bool? includePholus,
    bool? includeWhiteMoonSelena,
    bool? includeUranianTnps,
    String? aspectSet,
    String? orbProfile,
    double? orbScale,
    bool? applyingOnlyAspects,
    bool? includeDeclinationAspects,
    double? declinationOrbDeg,
    String? lotPolarityMode,
    String? sectDayBoundary,
    String? dignityTradition,
    bool? allowModernMasterOfNativity,
    String? firdariaNightRule,
    String? wheelOrientation,
    double? wheelRotationOffsetDeg,
    String? wheelDirection,
    String? chartStyle,
    String? dashaSystem,
    String? dashaYearBasis,
    String? vedicPlanetLabelStyle,
    bool? showNakshatrasDefault,
    String? lunarMansions,
    bool? showAspectsDefault,
    bool? showLotsDefault,
    bool? showTransitsDefault,
    bool? showDegreeIndicatorsDefault,
    String? degreeLabelPrecision,
    String? zodiacRingStyle,
    double? planetGlyphSpreadDeg,
    bool? showRetrogradeBadge,
    bool? showOobBadge,
    bool? showKarakaBadges,
    bool? karakaEight,
    String? defaultTimePrecision,
    String? defaultTimelineSpan,
    bool? showArabicPartsDefault,
    List<String>? pinnedArabicPartIds,
    bool? showFixedStarsDefault,
    String? fixedStarCatalog,
    double? fixedStarOrbDeg,
    bool? fixedStarConjunctionsOnly,
    List<String>? pinnedFixedStarIds,
    bool? showAsteroidsOverlayDefault,
    String? asteroidCatalogTier,
    double? asteroidOrbDeg,
    bool? asteroidConjunctionsOnly,
    List<int>? pinnedAsteroidIds,
    List<int>? promotedAsteroidBodyIds,
    String? vargaDivision,
    VargaConventionsConfig? vargaConventions,
    ChartOverlayPreferencesConfig? chartOverlays,
  }) =>
      DefaultChartSettingsConfig(
        houseSystem: houseSystem ?? this.houseSystem,
        zodiacMode: zodiacMode ?? this.zodiacMode,
        siderealAyanamsa: siderealAyanamsa ?? this.siderealAyanamsa,
        siderealPreset: siderealPreset ?? this.siderealPreset,
        customZodiacOffsetDeg: customZodiacOffsetDeg ?? this.customZodiacOffsetDeg,
        coordinateCenter: coordinateCenter ?? this.coordinateCenter,
        observerElevationM: observerElevationM ?? this.observerElevationM,
        positionMode: positionMode ?? this.positionMode,
        planeMode: planeMode ?? this.planeMode,
        nutationEnabled: nutationEnabled ?? this.nutationEnabled,
        harmonicNumber: harmonicNumber ?? this.harmonicNumber,
        parallaxMoonCorrection: parallaxMoonCorrection ?? this.parallaxMoonCorrection,
        bodyPreset: bodyPreset ?? this.bodyPreset,
        defaultBodyIds: defaultBodyIds ?? this.defaultBodyIds,
        midpointBodyIds: midpointBodyIds ?? this.midpointBodyIds,
        nodeType: nodeType ?? this.nodeType,
        includeSouthNode: includeSouthNode ?? this.includeSouthNode,
        lilithType: lilithType ?? this.lilithType,
        includeMajorAsteroids: includeMajorAsteroids ?? this.includeMajorAsteroids,
        includePholus: includePholus ?? this.includePholus,
        includeWhiteMoonSelena: includeWhiteMoonSelena ?? this.includeWhiteMoonSelena,
        includeUranianTnps: includeUranianTnps ?? this.includeUranianTnps,
        aspectSet: aspectSet ?? this.aspectSet,
        orbProfile: orbProfile ?? this.orbProfile,
        orbScale: orbScale ?? this.orbScale,
        applyingOnlyAspects: applyingOnlyAspects ?? this.applyingOnlyAspects,
        includeDeclinationAspects:
            includeDeclinationAspects ?? this.includeDeclinationAspects,
        declinationOrbDeg: declinationOrbDeg ?? this.declinationOrbDeg,
        lotPolarityMode: lotPolarityMode ?? this.lotPolarityMode,
        sectDayBoundary: sectDayBoundary ?? this.sectDayBoundary,
        dignityTradition: dignityTradition ?? this.dignityTradition,
        allowModernMasterOfNativity:
            allowModernMasterOfNativity ?? this.allowModernMasterOfNativity,
        firdariaNightRule: firdariaNightRule ?? this.firdariaNightRule,
        wheelOrientation: wheelOrientation ?? this.wheelOrientation,
        wheelRotationOffsetDeg:
            wheelRotationOffsetDeg ?? this.wheelRotationOffsetDeg,
        wheelDirection: wheelDirection ?? this.wheelDirection,
        chartStyle: chartStyle ?? this.chartStyle,
        dashaSystem: dashaSystem ?? this.dashaSystem,
        dashaYearBasis: dashaYearBasis ?? this.dashaYearBasis,
        vedicPlanetLabelStyle:
            vedicPlanetLabelStyle ?? this.vedicPlanetLabelStyle,
        showNakshatrasDefault:
            showNakshatrasDefault ?? this.showNakshatrasDefault,
        lunarMansions: lunarMansions ?? this.lunarMansions,
        showAspectsDefault: showAspectsDefault ?? this.showAspectsDefault,
        showLotsDefault: showLotsDefault ?? this.showLotsDefault,
        showTransitsDefault: showTransitsDefault ?? this.showTransitsDefault,
        showDegreeIndicatorsDefault:
            showDegreeIndicatorsDefault ?? this.showDegreeIndicatorsDefault,
        degreeLabelPrecision: degreeLabelPrecision ?? this.degreeLabelPrecision,
        zodiacRingStyle: zodiacRingStyle ?? this.zodiacRingStyle,
        planetGlyphSpreadDeg:
            planetGlyphSpreadDeg ?? this.planetGlyphSpreadDeg,
        showRetrogradeBadge: showRetrogradeBadge ?? this.showRetrogradeBadge,
        showOobBadge: showOobBadge ?? this.showOobBadge,
        showKarakaBadges: showKarakaBadges ?? this.showKarakaBadges,
        karakaEight: karakaEight ?? this.karakaEight,
        defaultTimePrecision: defaultTimePrecision ?? this.defaultTimePrecision,
        defaultTimelineSpan: defaultTimelineSpan ?? this.defaultTimelineSpan,
        showArabicPartsDefault:
            showArabicPartsDefault ?? this.showArabicPartsDefault,
        pinnedArabicPartIds: pinnedArabicPartIds ?? this.pinnedArabicPartIds,
        showFixedStarsDefault:
            showFixedStarsDefault ?? this.showFixedStarsDefault,
        fixedStarCatalog: fixedStarCatalog ?? this.fixedStarCatalog,
        fixedStarOrbDeg: fixedStarOrbDeg ?? this.fixedStarOrbDeg,
        fixedStarConjunctionsOnly:
            fixedStarConjunctionsOnly ?? this.fixedStarConjunctionsOnly,
        pinnedFixedStarIds: pinnedFixedStarIds ?? this.pinnedFixedStarIds,
        showAsteroidsOverlayDefault:
            showAsteroidsOverlayDefault ?? this.showAsteroidsOverlayDefault,
        asteroidCatalogTier: asteroidCatalogTier ?? this.asteroidCatalogTier,
        asteroidOrbDeg: asteroidOrbDeg ?? this.asteroidOrbDeg,
        asteroidConjunctionsOnly:
            asteroidConjunctionsOnly ?? this.asteroidConjunctionsOnly,
        pinnedAsteroidIds: pinnedAsteroidIds ?? this.pinnedAsteroidIds,
        promotedAsteroidBodyIds:
            promotedAsteroidBodyIds ?? this.promotedAsteroidBodyIds,
        vargaDivision: vargaDivision ?? this.vargaDivision,
        vargaConventions: vargaConventions ?? this.vargaConventions,
        chartOverlays: chartOverlays ?? this.chartOverlays,
      );
}

class ChartSettingsPresetMeta {
  final String id;
  final String name;
  final String badge;
  final DefaultChartSettingsConfig settings;

  const ChartSettingsPresetMeta({
    required this.id,
    required this.name,
    required this.badge,
    required this.settings,
  });
}

const List<ChartSettingsPresetMeta> kChartSettingsPresets = [
  ChartSettingsPresetMeta(
    id: 'parabola_standard',
    name: 'PARABOLA Standard',
    badge: 'DEFAULT',
    settings: DefaultChartSettingsConfig(),
  ),
  ChartSettingsPresetMeta(
    id: 'hellenistic_purist',
    name: 'Hellenistic Purist',
    badge: 'ANCIENT',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'W',
      bodyPreset: 'classical_7',
      includeSouthNode: true,
      aspectSet: 'whole_sign',
      orbProfile: 'hellenistic_3deg',
      zodiacRingStyle: 'bounds_egyptian',
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'vedic_jyotish',
    name: 'Jyotish / Sidereal',
    badge: 'SIDEREAL',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'W',
      zodiacMode: 'sidereal',
      siderealAyanamsa: 1,
      parallaxMoonCorrection: true,
      bodyPreset: 'classical_7',
      includeSouthNode: true,
      aspectSet: 'whole_sign',
      chartStyle: 'vedic_north',
      dashaSystem: 'vimshottari',
      dashaYearBasis: 'tropical_365_2422',
      vedicPlanetLabelStyle: 'vedic_abbr',
      showNakshatrasDefault: true,
      zodiacRingStyle: 'decans',
      showLotsDefault: false,
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'actual_sky',
    name: 'Actual Sky',
    badge: 'SKY',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'P',
      zodiacMode: 'actual_sky',
      chartStyle: 'actual_sky',
      showFixedStarsDefault: true,
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'modern_psychological',
    name: 'Modern Psychological',
    badge: 'MODERN',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'P',
      bodyPreset: 'modern_full',
      lilithType: 'true_osculating',
      includeMajorAsteroids: true,
      aspectSet: 'modern_minor',
      dignityTradition: 'both',
      zodiacRingStyle: 'element_tint',
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'uranian_cosmobiology',
    name: 'Uranian & Cosmobiology',
    badge: 'URANIAN',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'X',
      harmonicNumber: 4,
      bodyPreset: 'uranian_tnp',
      nodeType: 'mean',
      includeUranianTnps: true,
      aspectSet: 'uranian_hard',
      orbProfile: 'uranian_1_5deg',
      wheelOrientation: 'aries_left',
      showLotsDefault: false,
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'astronomer_odd_lab',
    name: 'Astronomer Odd Lab',
    badge: 'ODD / LAB',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'M',
      coordinateCenter: 'topocentric',
      positionMode: 'true_geometric',
      parallaxMoonCorrection: true,
      bodyPreset: 'modern_full',
      includePholus: true,
      includeDeclinationAspects: true,
      declinationOrbDeg: 1.0,
      orbProfile: 'tight',
      wheelOrientation: 'mc_top',
      degreeLabelPrecision: 'decimal',
    ),
  ),
  ChartSettingsPresetMeta(
    id: 'draconic_mystic',
    name: 'Draconic & Harmonic',
    badge: 'DRACONIC',
    settings: DefaultChartSettingsConfig(
      houseSystem: 'W',
      zodiacMode: 'draconic',
      harmonicNumber: 5,
      includeSouthNode: true,
      includeWhiteMoonSelena: true,
      aspectSet: 'kepler_harmonic',
      wheelOrientation: 'south_up',
      zodiacRingStyle: 'decans',
    ),
  ),
];

class InvestigatorProfileConfig {
  final String displayName;
  final String handle;
  final String pronouns;
  final String focusTradition;
  final String bio;
  final String primaryLanguage;
  final String? secondaryLanguage;
  final String activeLanguage;
  final String? caseId;
  final String? chartId;
  final bool promptCompleted;
  final bool welcomeCompleted;

  const InvestigatorProfileConfig({
    this.displayName = '',
    this.handle = '',
    this.pronouns = '',
    this.focusTradition = 'eclectic',
    this.bio = '',
    this.primaryLanguage = 'en',
    this.secondaryLanguage,
    this.activeLanguage = 'en',
    this.caseId,
    this.chartId,
    this.promptCompleted = false,
    this.welcomeCompleted = false,
  });

  bool get hasProfile => displayName.trim().isNotEmpty || caseId != null;

  String get effectiveLanguage {
    final normPrimary = normalizeLanguageCode(primaryLanguage);
    final normSec = normalizeOptionalLanguageCode(secondaryLanguage);
    final raw = activeLanguage.trim();
    if (raw.isEmpty) return normPrimary;
    final normActive = normalizeLanguageCode(raw);
    if (normActive == normPrimary || (normSec != null && normActive == normSec)) {
      return normActive;
    }
    return normPrimary;
  }

  bool get hasDualLanguage {
    final normPrimary = normalizeLanguageCode(primaryLanguage);
    final normSec = normalizeOptionalLanguageCode(secondaryLanguage);
    return normSec != null && normSec != normPrimary;
  }

  factory InvestigatorProfileConfig.fromWire(Map<String, dynamic> j) {
    final primary = normalizeLanguageCode(j['primaryLanguage'] as String?);
    final rawSec = normalizeOptionalLanguageCode(j['secondaryLanguage'] as String?);
    final secondary = (rawSec != null && rawSec != primary) ? rawSec : null;
    final rawActive = (j['activeLanguage'] as String?)?.trim() ?? '';
    final active = rawActive.isEmpty
        ? primary
        : normalizeLanguageCode(rawActive);
    return InvestigatorProfileConfig(
      displayName: (j['displayName'] as String?) ?? '',
      handle: (j['handle'] as String?) ?? '',
      pronouns: (j['pronouns'] as String?) ?? '',
      focusTradition: (j['focusTradition'] as String?) ?? 'eclectic',
      bio: (j['bio'] as String?) ?? '',
      primaryLanguage: primary,
      secondaryLanguage: secondary,
      activeLanguage:
          (active == primary || active == secondary) ? active : primary,
      caseId: j['caseId'] as String?,
      chartId: j['chartId'] as String?,
      promptCompleted: j['promptCompleted'] == true,
      welcomeCompleted: j['welcomeCompleted'] == true,
    );
  }

  Map<String, dynamic> toWire() => {
        'displayName': displayName,
        'handle': handle,
        'pronouns': pronouns,
        'focusTradition': focusTradition,
        'bio': bio,
        'primaryLanguage': normalizeLanguageCode(primaryLanguage),
        if (normalizeOptionalLanguageCode(secondaryLanguage) != null &&
            normalizeOptionalLanguageCode(secondaryLanguage) !=
                normalizeLanguageCode(primaryLanguage))
          'secondaryLanguage': normalizeOptionalLanguageCode(secondaryLanguage),
        'activeLanguage': effectiveLanguage,
        if (caseId != null) 'caseId': caseId,
        if (chartId != null) 'chartId': chartId,
        'promptCompleted': promptCompleted,
        'welcomeCompleted': welcomeCompleted,
      };

  InvestigatorProfileConfig copyWith({
    String? displayName,
    String? handle,
    String? pronouns,
    String? focusTradition,
    String? bio,
    String? primaryLanguage,
    String? secondaryLanguage,
    bool clearSecondaryLanguage = false,
    String? activeLanguage,
    String? caseId,
    bool clearCaseId = false,
    String? chartId,
    bool clearChartId = false,
    bool? promptCompleted,
    bool? welcomeCompleted,
  }) =>
      InvestigatorProfileConfig(
        displayName: displayName ?? this.displayName,
        handle: handle ?? this.handle,
        pronouns: pronouns ?? this.pronouns,
        focusTradition: focusTradition ?? this.focusTradition,
        bio: bio ?? this.bio,
        primaryLanguage: primaryLanguage ?? this.primaryLanguage,
        secondaryLanguage: clearSecondaryLanguage
            ? null
            : (secondaryLanguage ?? this.secondaryLanguage),
        activeLanguage: activeLanguage ?? this.activeLanguage,
        caseId: clearCaseId ? null : (caseId ?? this.caseId),
        chartId: clearChartId ? null : (chartId ?? this.chartId),
        promptCompleted: promptCompleted ?? this.promptCompleted,
        welcomeCompleted: welcomeCompleted ?? this.welcomeCompleted,
      );
}

class SavedWorkspaceTabConfig {
  final String id;
  final String kind;
  final String title;
  final String route;
  final String argsJson;
  final bool pinned;
  final String? groupId;
  final String? groupColor;
  final bool linkedTime;

  const SavedWorkspaceTabConfig({
    required this.id,
    this.kind = 'chart',
    required this.title,
    required this.route,
    this.argsJson = '',
    this.pinned = false,
    this.groupId,
    this.groupColor,
    this.linkedTime = false,
  });

  factory SavedWorkspaceTabConfig.fromWire(Map<String, dynamic> j) =>
      SavedWorkspaceTabConfig(
        id: (j['id'] as String?) ?? '',
        kind: (j['kind'] as String?) ?? 'chart',
        title: (j['title'] as String?) ?? 'Tab',
        route: (j['route'] as String?) ?? '/',
        argsJson: (j['argsJson'] as String?) ?? '',
        pinned: j['pinned'] == true,
        groupId: j['groupId'] as String?,
        groupColor: j['groupColor'] as String?,
        linkedTime: j['linkedTime'] == true,
      );

  Map<String, dynamic> toWire() => {
        'id': id,
        'kind': kind,
        'title': title,
        'route': route,
        'argsJson': argsJson,
        'pinned': pinned,
        if (groupId != null) 'groupId': groupId,
        if (groupColor != null) 'groupColor': groupColor,
        'linkedTime': linkedTime,
      };
}

class WorkspacePreferencesConfig {
  final bool multiTabEnabled;
  final bool multiWindowEnabled;
  final bool reopenTabsOnStartup;
  final bool linkTimeAcrossSplit;
  final String tabBarPosition;
  final List<SavedWorkspaceTabConfig> savedTabs;
  final int activeTabIndex;
  final String exposureLevel; // standard | advanced | research
  final List<PinnedFeatureRefConfig> pinnedDashboardFeatures;
  final List<PinnedFeatureRefConfig> recentDashboardFeatures;
  /// 'cases' or 'here_and_now'.
  final String homePage;
  bool get homeIsHereAndNow => homePage == 'here_and_now';
  final ShareDefaultsConfig shareDefaults;
  /// Sticker Studio designs: `{template, banner?, tagline?, accentArgb?, icon?}`.
  final List<Map<String, dynamic>> customStickers;
  /// Store editions: the user opted in to sponsor placements. Off by default;
  /// until it is on, no ad SDK starts and nothing reaches an ad network.
  final bool sponsorOptIn;
  /// The first-run opt-in question was answered (either way).
  final bool sponsorPromptAnswered;
  /// Show the contextual Share action (profile on Home, the open chart or case
  /// elsewhere) in the Connections & Sharing surface.
  final bool showShareIcon;
  /// Show the Cast / wide TV stage action.
  final bool showCastIcon;
  /// Show the LAN sync / device pairing action.
  final bool showLanSyncIcon;
  /// Retry authenticated reconnection to already-paired devices after a
  /// disconnect. Pairing keys persist, so no new pairing window is opened.
  final bool autoReconnectPairedDevices;

  const WorkspacePreferencesConfig({
    this.sponsorOptIn = false,
    this.sponsorPromptAnswered = false,
    this.showShareIcon = true,
    this.showCastIcon = true,
    this.showLanSyncIcon = true,
    this.autoReconnectPairedDevices = true,
    this.homePage = 'cases',
    this.shareDefaults = const ShareDefaultsConfig(),
    this.customStickers = const [],
    this.multiTabEnabled = false,
    this.multiWindowEnabled = true,
    this.reopenTabsOnStartup = true,
    this.linkTimeAcrossSplit = true,
    this.tabBarPosition = 'top',
    this.savedTabs = const [],
    this.activeTabIndex = 0,
    this.exposureLevel = 'standard',
    this.pinnedDashboardFeatures = const [],
    this.recentDashboardFeatures = const [],
  });

  static String _sanitizeExposure(String? raw) {
    switch ((raw ?? 'standard').trim().toLowerCase()) {
      case 'advanced':
        return 'advanced';
      case 'research':
        return 'research';
      default:
        return 'standard';
    }
  }

  static List<PinnedFeatureRefConfig> _parsePins(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => PinnedFeatureRefConfig.fromWire(m.cast<String, dynamic>()))
        .where((p) => p.id.isNotEmpty)
        .toList();
  }

  factory WorkspacePreferencesConfig.fromWire(Map<String, dynamic> j) {
    final pos = ((j['tabBarPosition'] as String?) ?? 'top').trim().toLowerCase();
    final tabs = ((j['savedTabs'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => SavedWorkspaceTabConfig.fromWire(m.cast<String, dynamic>()))
        .where((t) => t.route.trim().isNotEmpty)
        .toList();
    return WorkspacePreferencesConfig(
      multiTabEnabled: j['multiTabEnabled'] == true,
      multiWindowEnabled: j['multiWindowEnabled'] != false,
      reopenTabsOnStartup: j['reopenTabsOnStartup'] != false,
      linkTimeAcrossSplit: j['linkTimeAcrossSplit'] != false,
      tabBarPosition: pos == 'bottom' ? 'bottom' : 'top',
      savedTabs: tabs,
      activeTabIndex: ((j['activeTabIndex'] as num?)?.toInt() ?? 0)
          .clamp(0, tabs.isEmpty ? 0 : tabs.length - 1),
      exposureLevel: _sanitizeExposure(j['exposureLevel'] as String?),
      pinnedDashboardFeatures: _parsePins(j['pinnedDashboardFeatures']),
      recentDashboardFeatures: _parsePins(j['recentDashboardFeatures']),
      homePage: j['homePage'] == 'here_and_now' ? 'here_and_now' : 'cases',
      shareDefaults: ShareDefaultsConfig.fromWire(
          (j['shareDefaults'] as Map?)?.cast<String, dynamic>() ?? const {}),
      customStickers: ((j['customStickers'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(),
      sponsorOptIn: j['sponsorOptIn'] == true,
      sponsorPromptAnswered: j['sponsorPromptAnswered'] == true,
      showShareIcon: j['showShareIcon'] != false,
      showCastIcon: j['showCastIcon'] != false,
      showLanSyncIcon: j['showLanSyncIcon'] != false,
      autoReconnectPairedDevices: j['autoReconnectPairedDevices'] != false,
    );
  }

  Map<String, dynamic> toWire() => {
        'sponsorOptIn': sponsorOptIn,
        'sponsorPromptAnswered': sponsorPromptAnswered,
        'showShareIcon': showShareIcon,
        'showCastIcon': showCastIcon,
        'showLanSyncIcon': showLanSyncIcon,
        'autoReconnectPairedDevices': autoReconnectPairedDevices,
        'multiTabEnabled': multiTabEnabled,
        'multiWindowEnabled': multiWindowEnabled,
        'reopenTabsOnStartup': reopenTabsOnStartup,
        'linkTimeAcrossSplit': linkTimeAcrossSplit,
        'tabBarPosition': tabBarPosition,
        'savedTabs': savedTabs.map((t) => t.toWire()).toList(),
        'activeTabIndex': activeTabIndex,
        'exposureLevel': exposureLevel,
        'pinnedDashboardFeatures':
            pinnedDashboardFeatures.map((p) => p.toWire()).toList(),
        'recentDashboardFeatures':
            recentDashboardFeatures.map((p) => p.toWire()).toList(),
        'homePage': homePage,
        'shareDefaults': shareDefaults.toWire(),
        'customStickers': customStickers,
      };

  WorkspacePreferencesConfig copyWith({
    bool? multiTabEnabled,
    bool? multiWindowEnabled,
    bool? reopenTabsOnStartup,
    bool? linkTimeAcrossSplit,
    String? tabBarPosition,
    List<SavedWorkspaceTabConfig>? savedTabs,
    int? activeTabIndex,
    String? exposureLevel,
    List<PinnedFeatureRefConfig>? pinnedDashboardFeatures,
    List<PinnedFeatureRefConfig>? recentDashboardFeatures,
    String? homePage,
    ShareDefaultsConfig? shareDefaults,
    List<Map<String, dynamic>>? customStickers,
    bool? sponsorOptIn,
    bool? sponsorPromptAnswered,
    bool? showShareIcon,
    bool? showCastIcon,
    bool? showLanSyncIcon,
    bool? autoReconnectPairedDevices,
  }) =>
      WorkspacePreferencesConfig(
        sponsorOptIn: sponsorOptIn ?? this.sponsorOptIn,
        sponsorPromptAnswered: sponsorPromptAnswered ?? this.sponsorPromptAnswered,
        showShareIcon: showShareIcon ?? this.showShareIcon,
        showCastIcon: showCastIcon ?? this.showCastIcon,
        showLanSyncIcon: showLanSyncIcon ?? this.showLanSyncIcon,
        autoReconnectPairedDevices:
            autoReconnectPairedDevices ?? this.autoReconnectPairedDevices,
        homePage: homePage ?? this.homePage,
        shareDefaults: shareDefaults ?? this.shareDefaults,
        customStickers: customStickers ?? this.customStickers,
        multiTabEnabled: multiTabEnabled ?? this.multiTabEnabled,
        multiWindowEnabled: multiWindowEnabled ?? this.multiWindowEnabled,
        reopenTabsOnStartup: reopenTabsOnStartup ?? this.reopenTabsOnStartup,
        linkTimeAcrossSplit: linkTimeAcrossSplit ?? this.linkTimeAcrossSplit,
        tabBarPosition: tabBarPosition ?? this.tabBarPosition,
        savedTabs: savedTabs ?? this.savedTabs,
        activeTabIndex: activeTabIndex ?? this.activeTabIndex,
        exposureLevel: exposureLevel ?? this.exposureLevel,
        pinnedDashboardFeatures:
            pinnedDashboardFeatures ?? this.pinnedDashboardFeatures,
        recentDashboardFeatures:
            recentDashboardFeatures ?? this.recentDashboardFeatures,
      );
}

/// What the share sheets start with (persisted in workspace preferences).
class ShareDefaultsConfig {
  final String? qrThemeId;
  final bool includeNotes;
  final bool includeZr;
  final bool preferChartCode;
  final bool stickerDieCut;

  const ShareDefaultsConfig({
    this.qrThemeId,
    this.includeNotes = true,
    this.includeZr = true,
    this.preferChartCode = true,
    this.stickerDieCut = true,
  });

  factory ShareDefaultsConfig.fromWire(Map<String, dynamic> j) => ShareDefaultsConfig(
        qrThemeId: j['qrThemeId'] as String?,
        includeNotes: j['includeNotes'] != false,
        includeZr: j['includeZr'] != false,
        preferChartCode: j['preferChartCode'] != false,
        stickerDieCut: j['stickerDieCut'] != false,
      );

  Map<String, dynamic> toWire() => {
        if (qrThemeId != null) 'qrThemeId': qrThemeId,
        'includeNotes': includeNotes,
        'includeZr': includeZr,
        'preferChartCode': preferChartCode,
        'stickerDieCut': stickerDieCut,
      };

  ShareDefaultsConfig copyWith({
    String? qrThemeId,
    bool? includeNotes,
    bool? includeZr,
    bool? preferChartCode,
    bool? stickerDieCut,
  }) =>
      ShareDefaultsConfig(
        qrThemeId: qrThemeId ?? this.qrThemeId,
        includeNotes: includeNotes ?? this.includeNotes,
        includeZr: includeZr ?? this.includeZr,
        preferChartCode: preferChartCode ?? this.preferChartCode,
        stickerDieCut: stickerDieCut ?? this.stickerDieCut,
      );
}

class DetectedUserLocationConfig {
  final double lat;
  final double lon;
  final String locationName;
  final String timezone;
  final String source;
  final String detectedAtUtc;
  final bool autoDetectEnabled;

  const DetectedUserLocationConfig({
    this.lat = 51.4779,
    this.lon = -0.0015,
    this.locationName = 'Greenwich Observatory',
    this.timezone = 'UTC',
    this.source = 'fallback',
    this.detectedAtUtc = '',
    this.autoDetectEnabled = true,
  });

  bool get isFallback => source == 'fallback';

  Map<String, dynamic> toCityMap() => {
        'name': locationName,
        'lat': lat,
        'lon': lon,
        'timezone': timezone,
      };

  factory DetectedUserLocationConfig.fromWire(Map<String, dynamic> j) =>
      DetectedUserLocationConfig(
        lat: (j['lat'] as num?)?.toDouble() ?? 51.4779,
        lon: (j['lon'] as num?)?.toDouble() ?? -0.0015,
        locationName:
            ((j['locationName'] as String?) ?? 'Greenwich Observatory').trim(),
        timezone: ((j['timezone'] as String?) ?? 'UTC').trim(),
        source: ((j['source'] as String?) ?? 'detected').trim(),
        detectedAtUtc: ((j['detectedAtUtc'] as String?) ?? '').trim(),
        autoDetectEnabled: j['autoDetectEnabled'] != false,
      );

  Map<String, dynamic> toWire() => {
        'lat': lat,
        'lon': lon,
        'locationName': locationName,
        'timezone': timezone,
        'source': source,
        'detectedAtUtc': detectedAtUtc,
        'autoDetectEnabled': autoDetectEnabled,
      };

  DetectedUserLocationConfig copyWith({
    double? lat,
    double? lon,
    String? locationName,
    String? timezone,
    String? source,
    String? detectedAtUtc,
    bool? autoDetectEnabled,
  }) =>
      DetectedUserLocationConfig(
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        locationName: locationName ?? this.locationName,
        timezone: timezone ?? this.timezone,
        source: source ?? this.source,
        detectedAtUtc: detectedAtUtc ?? this.detectedAtUtc,
        autoDetectEnabled: autoDetectEnabled ?? this.autoDetectEnabled,
      );
}

class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();

  ParabolaThemePalette _activeTheme = kCupertinoMidnightPalette;
  List<ParabolaThemePalette> _themes = List<ParabolaThemePalette>.from(kBuiltinThemes);
  List<ParabolaThemePalette> _customThemes = const [];
  AccessibilityConfig _accessibility = const AccessibilityConfig();
  KnowledgeLensConfig _knowledgeLenses = const KnowledgeLensConfig();
  List<String> _unlockedExperiments = const [];
  List<String> _timelineActivityLenses =
      List<String>.from(kDefaultTimelineActivityLenses);
  ChartAppearanceConfig _chartAppearance = const ChartAppearanceConfig();
  DefaultChartSettingsConfig _defaultChartSettings =
      const DefaultChartSettingsConfig();
  InvestigatorProfileConfig _investigatorProfile =
      const InvestigatorProfileConfig();
  WorkspacePreferencesConfig _workspacePreferences =
      const WorkspacePreferencesConfig();
  DetectedUserLocationConfig? _userLocation;
  int _knowledgeRevision = 0;
  bool _developerOptionsEnabled = false;
  bool cycleMapConfirmed = false;
  ThemeContrastSummary _contrast =
      ThemeContrastSummary.computeLocal(kCupertinoMidnightPalette);
  bool _syncedFromRust = false;

  /// Ring buffer of live screen-reader announcements (verified by widget tests).
  final List<String> recentAnnouncements = <String>[];

  ParabolaThemePalette get activeTheme => _activeTheme;

  /// On when chosen, or (on "System") when the OS asks for more contrast.
  bool get highVisibilityActive => switch (_accessibility.highVisibility) {
        'on' => true,
        'off' => false,
        _ => ui.PlatformDispatcher.instance.accessibilityFeatures.highContrast,
      };

  /// On when chosen, or when the OS asks to reduce motion (iOS Reduce Motion,
  /// Android "Remove animations"). Windows does not pass this on, so there
  /// the in-app Reduce motion switch is the way.
  bool get reduceMotionActive =>
      _accessibility.reduceMotion || ui.PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;

  /// On when chosen, or while a screen reader (VoiceOver, TalkBack, Narrator,
  /// Orca) or Switch Control is driving the app.
  bool get screenReaderActive =>
      _accessibility.screenReaderOptimized || ui.PlatformDispatcher.instance.accessibilityFeatures.accessibleNavigation;

  ParabolaThemePalette? _hvBase, _hvPalette, _ccBase, _ccPalette;
  Map<String, String>? _ccColors;

  ParabolaThemePalette? _paintPalette;

  /// Runs [paint] with [palette] standing in for the active theme, so the chart
  /// painters can draw on white paper whatever theme is on screen. Only for
  /// synchronous work: nothing else may read colours while it runs.
  T withPaintPalette<T>(ParabolaThemePalette palette, T Function() paint) {
    final outer = _paintPalette;
    _paintPalette = palette;
    try {
      return paint();
    } finally {
      _paintPalette = outer;
    }
  }

  /// The palette screens actually draw with.
  ParabolaThemePalette get effectiveTheme {
    if (_paintPalette != null) return _paintPalette!;
    var base = _activeTheme;
    if (highVisibilityActive) {
      if (!identical(_hvBase, _activeTheme) || _hvPalette == null) {
        _hvBase = _activeTheme;
        _hvPalette = highVisibilityPalette(_activeTheme);
      }
      base = _hvPalette!;
    }
    final colors = _chartAppearance.chartColors;
    if (colors.isEmpty) return base;
    if (!identical(_ccBase, base) || !identical(_ccColors, colors)) {
      _ccBase = base;
      _ccColors = colors;
      _ccPalette = base.withChartColors(colors);
    }
    return _ccPalette!;
  }

  /// The OS changed an accessibility setting (e.g. Increase Contrast).
  void systemAccessibilityChanged() => notifyListeners();
  List<ParabolaThemePalette> get themes => List.unmodifiable(_themes);
  List<ParabolaThemePalette> get customThemes => List.unmodifiable(_customThemes);
  AccessibilityConfig get accessibility => _accessibility;
  KnowledgeLensConfig get knowledgeLenses => _knowledgeLenses;
  /// Hidden modes the user switched on from a knowledge article.
  List<String> get unlockedExperiments => _unlockedExperiments;
  bool isExperimentUnlocked(String id) => _unlockedExperiments.contains(id);
  List<String> get timelineActivityLenses =>
      List<String>.unmodifiable(_timelineActivityLenses);
  bool get allTimelineLensesActive => kAllTimelineActivityLenses
      .every((id) => _timelineActivityLenses.contains(id));
  ChartAppearanceConfig get chartAppearance => _chartAppearance;
  DefaultChartSettingsConfig get defaultChartSettings => _defaultChartSettings;
  InvestigatorProfileConfig get investigatorProfile => _investigatorProfile;
  String get activeLanguageCode => _investigatorProfile.effectiveLanguage;
  String? get secondaryLanguageCode =>
      _investigatorProfile.hasDualLanguage
          ? normalizeOptionalLanguageCode(_investigatorProfile.secondaryLanguage)
          : null;
  bool get hasDualLanguageToggle => _investigatorProfile.hasDualLanguage;
  bool get isRtlLanguage => languageOptionFor(activeLanguageCode).isRtl;
  Locale get activeLocale => languageOptionFor(activeLanguageCode).locale;
  bool get isTraditionalLensActive =>
      (_knowledgeLenses.isLensActive('hellenistic') ||
          _knowledgeLenses.isLensActive('medieval')) &&
      _defaultChartSettings.dignityTradition != 'modern';
  String get preferredMasterOfNativityLens {
    final hasHel = _knowledgeLenses.isLensActive('hellenistic');
    final hasMed = _knowledgeLenses.isLensActive('medieval');
    if (hasHel && !hasMed) return 'hellenistic';
    if (hasHel && _investigatorProfile.focusTradition == 'hellenistic') {
      return 'hellenistic';
    }
    return 'medieval';
  }
  WorkspacePreferencesConfig get workspacePreferences => _workspacePreferences;
  DetectedUserLocationConfig? get userLocation => _userLocation;
  bool get multiTabEnabled => _workspacePreferences.multiTabEnabled;
  bool get multiWindowEnabled => _workspacePreferences.multiWindowEnabled;
  String get exposureLevel => _workspacePreferences.exposureLevel;
  List<PinnedFeatureRefConfig> get pinnedDashboardFeatures =>
      List.unmodifiable(_workspacePreferences.pinnedDashboardFeatures);
  List<PinnedFeatureRefConfig> get recentDashboardFeatures =>
      List.unmodifiable(_workspacePreferences.recentDashboardFeatures);
  bool isFeaturePinned(String id) =>
      _workspacePreferences.pinnedDashboardFeatures.any((p) => p.id == id);
  int get knowledgeRevision => _knowledgeRevision;
  bool get developerOptionsEnabled => _developerOptionsEnabled;
  ThemeContrastSummary get contrast => _contrast;

  void recordAnnouncement(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    recentAnnouncements.add(trimmed);
    if (recentAnnouncements.length > 40) {
      recentAnnouncements.removeAt(0);
    }
  }

  void ensureInitializedFromRust() {
    if (_syncedFromRust) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    syncFromRust();
  }

  void syncFromRust() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      // Debug builds: every gated feature (Ophiuchus suite, Human Design, tarot,
      // numerology…) shows without its unlock, so testers can try it all.
      final raw = (kDebugMode ? ParabolaBridge().setDebugUnlockAll(true) : null) ??
          ParabolaBridge().getUiPreferences();
      if (raw != null) {
        _applyRustPayload(raw);
        _syncedFromRust = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  void _applyRustPayload(Map<String, dynamic> raw) {
    final rawThemes = (raw['themes'] as List?) ?? const [];
    final parsedAll = rawThemes
        .whereType<Map>()
        .map((m) => ParabolaThemePalette.fromWire(m.cast<String, dynamic>()))
        .toList();
    if (parsedAll.isNotEmpty) {
      _themes = parsedAll;
    }
    final rawCustom = (raw['customThemes'] as List?) ?? const [];
    _customThemes = rawCustom
        .whereType<Map>()
        .map((m) => ParabolaThemePalette.fromWire(m.cast<String, dynamic>()))
        .toList();
    if (raw['activeTheme'] is Map) {
      _activeTheme = ParabolaThemePalette.fromWire(
          (raw['activeTheme'] as Map).cast<String, dynamic>());
    }
    if (raw['accessibility'] is Map) {
      _accessibility = AccessibilityConfig.fromWire(
          (raw['accessibility'] as Map).cast<String, dynamic>());
    }
    if (raw['developer'] is Map) {
      _developerOptionsEnabled =
          (raw['developer'] as Map)['developerOptionsEnabled'] == true;
    }
    if (raw['knowledgeLenses'] is Map) {
      _knowledgeLenses = KnowledgeLensConfig.fromWire(
          (raw['knowledgeLenses'] as Map).cast<String, dynamic>());
    }
    if (raw['unlockedExperiments'] is List) {
      _unlockedExperiments = List<String>.unmodifiable(
          (raw['unlockedExperiments'] as List).map((e) => e.toString()));
    }
    if (raw['timelineLenses'] is Map) {
      final rawList =
          ((raw['timelineLenses'] as Map)['enabledLenses'] as List?) ?? const [];
      final clean = <String>[];
      for (final e in rawList) {
        final s = e.toString().trim().toLowerCase();
        if (kAllTimelineActivityLenses.contains(s) && !clean.contains(s)) {
          clean.add(s);
        }
      }
      _timelineActivityLenses = clean;
    }
    if (raw['chartAppearance'] is Map) {
      _chartAppearance = ChartAppearanceConfig.fromWire(
          (raw['chartAppearance'] as Map).cast<String, dynamic>());
    }
    if (raw['defaultChartSettings'] is Map) {
      _defaultChartSettings = DefaultChartSettingsConfig.fromWire(
          (raw['defaultChartSettings'] as Map).cast<String, dynamic>());
    }
    if (raw['investigatorProfile'] is Map) {
      _investigatorProfile = InvestigatorProfileConfig.fromWire(
          (raw['investigatorProfile'] as Map).cast<String, dynamic>());
      KbLocalizer.ensureLoaded(_investigatorProfile.effectiveLanguage);
    }
    if (raw['workspace'] is Map) {
      _workspacePreferences = WorkspacePreferencesConfig.fromWire(
          (raw['workspace'] as Map).cast<String, dynamic>());
    }
    if (raw['exposureLevel'] is String && raw['workspace'] == null) {
      _workspacePreferences = _workspacePreferences.copyWith(
        exposureLevel: WorkspacePreferencesConfig._sanitizeExposure(
            raw['exposureLevel'] as String?),
      );
    }
    if (raw['pinnedDashboardFeatures'] is List && raw['workspace'] == null) {
      _workspacePreferences = _workspacePreferences.copyWith(
        pinnedDashboardFeatures:
            WorkspacePreferencesConfig._parsePins(raw['pinnedDashboardFeatures']),
      );
    }
    if (raw['recentDashboardFeatures'] is List && raw['workspace'] == null) {
      _workspacePreferences = _workspacePreferences.copyWith(
        recentDashboardFeatures:
            WorkspacePreferencesConfig._parsePins(raw['recentDashboardFeatures']),
      );
    }
    if (raw['userLocation'] is Map) {
      _userLocation = DetectedUserLocationConfig.fromWire(
          (raw['userLocation'] as Map).cast<String, dynamic>());
    }
    if (raw['contrast'] is Map) {
      _contrast = ThemeContrastSummary.fromWire(
          (raw['contrast'] as Map).cast<String, dynamic>());
    } else {
      _contrast = ThemeContrastSummary.computeLocal(_activeTheme);
    }
  }

  void setActiveTheme(String themeId, {bool persistToRust = true}) {
    final match = _themes.where((t) => t.id == themeId).firstOrNull;
    if (match != null) {
      _activeTheme = match;
      _contrast = ThemeContrastSummary.computeLocal(match);
    }
    _persistPrefs(
      () => ParabolaBridge().setActiveTheme(themeId),
      persistToRust: persistToRust,
    );
  }

  void saveCustomTheme(
    ParabolaThemePalette theme, {
    bool activate = true,
    bool persistToRust = true,
  }) {
    final nonBuiltin = theme.copyWith(isBuiltin: false);
    final updatedCustom = List<ParabolaThemePalette>.from(_customThemes);
    final idx = updatedCustom.indexWhere((t) => t.id == nonBuiltin.id);
    if (idx >= 0) {
      updatedCustom[idx] = nonBuiltin;
    } else {
      updatedCustom.add(nonBuiltin);
    }
    _customThemes = updatedCustom;
    _themes = [...kBuiltinThemes, ...updatedCustom];
    if (activate) {
      _activeTheme = nonBuiltin;
      _contrast = ThemeContrastSummary.computeLocal(nonBuiltin);
    }
    _persistPrefs(
      () => ParabolaBridge().saveCustomTheme(
        nonBuiltin.toWire(),
        activate: activate,
      ),
      persistToRust: persistToRust,
    );
  }

  void deleteCustomTheme(String themeId) {
    if (kBuiltinThemes.any((b) => b.id == themeId)) return;
    _customThemes = _customThemes.where((t) => t.id != themeId).toList();
    _themes = [...kBuiltinThemes, ..._customThemes];
    if (_activeTheme.id == themeId) {
      _activeTheme = kCupertinoMidnightPalette;
      _contrast = ThemeContrastSummary.computeLocal(_activeTheme);
    }
    _persistPrefs(() => ParabolaBridge().deleteCustomTheme(themeId));
  }

  void updateAccessibility(AccessibilityConfig next, {bool persistToRust = true}) {
    _accessibility = next;
    _persistPrefs(
      () => ParabolaBridge().setAccessibilityPreferences(next.toWire()),
      persistToRust: persistToRust,
    );
  }

  void setDeveloperOptionsEnabled(bool enabled, {bool persistToRust = true}) {
    _developerOptionsEnabled = enabled;
    _persistPrefs(
      () => ParabolaBridge().setDeveloperOptions(enabled),
      persistToRust: persistToRust,
    );
  }

  void markCycleMapConfirmed() {
    if (cycleMapConfirmed) return;
    cycleMapConfirmed = true;
    notifyListeners();
  }

  void bumpKnowledgeRevision() {
    _knowledgeRevision += 1;
    notifyListeners();
  }

  void setKnowledgeLenses({
    required bool showAllLenses,
    required List<String> enabledLenses,
    bool persistToRust = true,
  }) {
    final clean = <String>[];
    for (final item in enabledLenses) {
      final s = item.trim().toLowerCase();
      if (s.isNotEmpty && !clean.contains(s)) clean.add(s);
    }
    _knowledgeLenses = KnowledgeLensConfig(
      showAllLenses: showAllLenses,
      enabledLenses: clean,
    );
    _persistPrefs(
      () => ParabolaBridge().setKnowledgeLenses(
        showAllLenses: showAllLenses,
        enabledLenses: clean,
      ),
      persistToRust: persistToRust,
    );
  }

  void setExperimentUnlocked(String id, bool unlocked,
      {bool persistToRust = true}) {
    _unlockedExperiments = List<String>.unmodifiable([
      ..._unlockedExperiments.where((e) => e != id),
      if (unlocked) id,
    ]);
    _persistPrefs(
      () => ParabolaBridge().setExperimentUnlocked(id, unlocked),
      persistToRust: persistToRust,
    );
  }

  void toggleKnowledgeLens(
    String lensId, {
    List<String>? knownAllLensIds,
    bool persistToRust = true,
  }) {
    final norm = lensId.trim().toLowerCase();
    if (norm.isEmpty) return;
    final allIds = <String>{
      ...kDefaultKnowledgeLenses,
      ...?knownAllLensIds?.map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty),
      ..._knowledgeLenses.enabledLenses,
    }.toList();

    if (_knowledgeLenses.showAllLenses) {
      final next = allIds.where((id) => id != norm).toList();
      setKnowledgeLenses(
        showAllLenses: false,
        enabledLenses: next,
        persistToRust: persistToRust,
      );
      return;
    }

    final next = List<String>.from(_knowledgeLenses.enabledLenses);
    if (next.contains(norm)) {
      next.remove(norm);
    } else {
      next.add(norm);
    }
    final coversAll = allIds.isNotEmpty && allIds.every((id) => next.contains(id));
    setKnowledgeLenses(
      showAllLenses: coversAll,
      enabledLenses: coversAll ? allIds : next,
      persistToRust: persistToRust,
    );
  }

  void enableAllKnowledgeLenses({
    List<String>? knownAllLensIds,
    bool persistToRust = true,
  }) {
    final allIds = <String>{
      ...kDefaultKnowledgeLenses,
      ...?knownAllLensIds?.map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty),
      ..._knowledgeLenses.enabledLenses,
    }.toList();
    setKnowledgeLenses(
      showAllLenses: true,
      enabledLenses: allIds,
      persistToRust: persistToRust,
    );
  }

  void _persistPrefs(
    Map<String, dynamic>? Function() call, {
    bool persistToRust = true,
    bool notify = true,
  }) {
    if (persistToRust && _canPersistToRust) {
      try {
        final raw = call();
        if (raw != null) _applyRustPayload(raw);
      } catch (_) {}
    }
    if (notify) notifyListeners();
  }

  void setTimelineActivityLenses(
    List<String> enabledLenses, {
    bool persistToRust = true,
  }) {
    final clean = <String>[];
    for (final raw in enabledLenses) {
      final s = raw.trim().toLowerCase();
      if (kAllTimelineActivityLenses.contains(s) && !clean.contains(s)) {
        clean.add(s);
      }
    }
    _timelineActivityLenses = clean;
    _persistPrefs(
      () => ParabolaBridge().setTimelineLenses(clean),
      persistToRust: persistToRust,
    );
  }

  void toggleTimelineActivityLens(
    String lensId, {
    bool persistToRust = true,
  }) {
    final norm = lensId.trim().toLowerCase();
    if (!kAllTimelineActivityLenses.contains(norm)) return;
    final next = List<String>.from(_timelineActivityLenses);
    if (next.contains(norm)) {
      next.remove(norm);
    } else {
      next.add(norm);
    }
    setTimelineActivityLenses(next, persistToRust: persistToRust);
  }

  void enableAllTimelineActivityLenses({bool persistToRust = true}) {
    final allEnabled = allTimelineLensesActive;
    setTimelineActivityLenses(
      allEnabled ? kDefaultTimelineActivityLenses : kAllTimelineActivityLenses,
      persistToRust: persistToRust,
    );
  }

  void updateChartAppearance(
    ChartAppearanceConfig next, {
    bool persistToRust = true,
  }) {
    _chartAppearance = ChartAppearanceConfig(
      wallpaperKind: next.wallpaperKind,
      wallpaperPresetId: next.wallpaperPresetId,
      customWallpaperPath: next.customWallpaperPath,
      customWallpapers: next.customWallpapers,
      wallpaperDim: next.wallpaperDim.clamp(0.0, 0.85),
      wheelFrostedGlass: next.wheelFrostedGlass,
      wheelBlurSigma: next.wheelBlurSigma.clamp(0.0, 28.0),
      wheelGlassOpacity: next.wheelGlassOpacity.clamp(0.0, 0.96),
      glyphs: next.glyphs,
      chartColors: next.chartColors,
      aspectLineScale: next.aspectLineScale.clamp(0.5, 2.5),
    );
    GlyphAssetCache.instance.warmAll(_chartAppearance.glyphs);
    _persistPrefs(
      () => ParabolaBridge().setChartAppearance(_chartAppearance.toWire()),
      persistToRust: persistToRust,
    );
  }

  void importChartWallpaper(
    String sourcePath, {
    String? label,
    bool enableFrostedOnFirstWallpaper = true,
    bool persistToRust = true,
  }) {
    final trimmed = sourcePath.trim();
    if (trimmed.isEmpty) return;
    if (persistToRust &&
        ParabolaBridge.isAvailable &&
        (!Platform.environment.containsKey('FLUTTER_TEST') ||
            Platform.environment.containsKey('PARABOLA_VAULT_DIR'))) {
      try {
        final raw = ParabolaBridge().importChartWallpaper(
          sourcePath: trimmed,
          label: label,
        );
        if (raw != null) _applyRustPayload(raw);
        if (enableFrostedOnFirstWallpaper && !_chartAppearance.wheelFrostedGlass) {
          updateChartAppearance(
            _chartAppearance.copyWith(wheelFrostedGlass: true),
            persistToRust: true,
          );
          return;
        }
        notifyListeners();
        return;
      } catch (_) {}
    }
    _chartAppearance = _chartAppearance.copyWith(
      wallpaperKind: 'custom_file',
      customWallpaperPath: trimmed,
      wheelFrostedGlass:
          enableFrostedOnFirstWallpaper ? true : _chartAppearance.wheelFrostedGlass,
    );
    notifyListeners();
  }

  void selectCustomWallpaper(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    updateChartAppearance(
      _chartAppearance.copyWith(
        wallpaperKind: 'custom_file',
        customWallpaperPath: trimmed,
      ),
    );
  }

  void removeChartWallpaper(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return;
    if (_canPersistToRust) {
      try {
        final raw = ParabolaBridge().removeChartWallpaper(trimmed);
        if (raw != null) {
          _applyRustPayload(raw);
          notifyListeners();
          return;
        }
      } catch (_) {}
    }
    final current = _chartAppearance;
    final removedPaths = current.customWallpapers
        .where((w) => w.id == trimmed)
        .map((w) => w.path)
        .toList(growable: false);
    final remaining = current.customWallpapers
        .where((w) => w.id != trimmed)
        .toList(growable: false);
    var next = current.copyWith(customWallpapers: remaining);
    final wasActive = current.wallpaperKind == 'custom_file' &&
        removedPaths.contains(current.customWallpaperPath);
    if (wasActive) {
      if (remaining.isNotEmpty) {
        next = next.copyWith(
          wallpaperKind: 'custom_file',
          customWallpaperPath: remaining.first.path,
        );
      } else {
        next = next.copyWith(
          wallpaperKind: 'none',
          wallpaperPresetId: 'none',
          clearCustomWallpaper: true,
        );
      }
    }
    updateChartAppearance(next, persistToRust: false);
  }

  bool get _canPersistToRust =>
      ParabolaBridge.isAvailable &&
      (!Platform.environment.containsKey('FLUTTER_TEST') ||
          Platform.environment.containsKey('PARABOLA_VAULT_DIR'));

  // ── Planet glyph customisation ────────────────────────────────────────────

  void setGlyphStyle(GlyphStyleConfig glyphs, {bool persistToRust = true}) {
    updateChartAppearance(
      _chartAppearance.copyWith(glyphs: glyphs),
      persistToRust: persistToRust,
    );
  }

  void setGlyphPack(GlyphPack pack, {bool persistToRust = true}) {
    setGlyphStyle(
      _chartAppearance.glyphs.copyWith(pack: pack),
      persistToRust: persistToRust,
    );
  }

  void setDynamicSunMoon(bool enabled, {bool persistToRust = true}) {
    setGlyphStyle(
      _chartAppearance.glyphs.copyWith(dynamicSunMoon: enabled),
      persistToRust: persistToRust,
    );
  }

  void setGlyphText(
    String body,
    String? text, {
    bool persistToRust = true,
  }) {
    final current = _chartAppearance.glyphs.overrideFor(body);
    final clean = (text ?? '').trim();
    final next = (current ?? GlyphOverrideStyle(body: normalizeGlyphBody(body)))
        .copyWith(
      text: clean.isEmpty ? null : clean,
      clearText: clean.isEmpty,
    );
    setGlyphStyle(
      _chartAppearance.glyphs.withOverride(next),
      persistToRust: persistToRust,
    );
  }

  void setGlyphColor(
    String body,
    Color? color, {
    bool persistToRust = true,
  }) {
    final current = _chartAppearance.glyphs.overrideFor(body);
    final next = (current ?? GlyphOverrideStyle(body: normalizeGlyphBody(body)))
        .copyWith(
      color: color == null ? null : glyphColorToHex(color),
      clearColor: color == null,
    );
    setGlyphStyle(
      _chartAppearance.glyphs.withOverride(next),
      persistToRust: persistToRust,
    );
  }

  void clearGlyphOverride(String body, {bool persistToRust = true}) {
    setGlyphStyle(
      _chartAppearance.glyphs.withoutOverride(body),
      persistToRust: persistToRust,
    );
  }

  void resetGlyphOverrides({bool persistToRust = true}) {
    setGlyphStyle(
      _chartAppearance.glyphs.copyWith(overrides: const []),
      persistToRust: persistToRust,
    );
  }

  /// Copies a user image (PNG/JPG/WebP/SVG) into the Vault and points the
  /// body at it. The Rust side normalises raster framing and alpha so every
  /// uploaded glyph tints and optically scales consistently. When the native
  /// bridge is unavailable (widget tests, web preview) the absolute path is
  /// stored directly and decoded from disk instead.
  void importGlyphImage(
    String sourcePath,
    String body, {
    String? label,
    bool persistToRust = true,
  }) {
    final trimmed = sourcePath.trim();
    if (trimmed.isEmpty) return;
    final bodyKey = normalizeGlyphBody(body);
    if (bodyKey.isEmpty) return;
    if (persistToRust && _canPersistToRust) {
      try {
        final raw = ParabolaBridge().importGlyphImage(
          sourcePath: trimmed,
          body: bodyKey,
          label: label,
        );
        if (raw != null) {
          _applyRustPayload(raw);
          GlyphAssetCache.instance.warmAll(_chartAppearance.glyphs);
          notifyListeners();
          return;
        }
      } catch (_) {}
    }
    final current = _chartAppearance.glyphs.overrideFor(bodyKey);
    final next =
        (current ?? GlyphOverrideStyle(body: bodyKey)).copyWith(
      asset: trimmed,
      clearText: true,
    );
    setGlyphStyle(
      _chartAppearance.glyphs.withOverride(next),
      persistToRust: persistToRust,
    );
    GlyphAssetCache.instance.warm(trimmed);
  }

  void updateDefaultChartSettings(
    DefaultChartSettingsConfig next, {
    bool persistToRust = true,
  }) {
    _defaultChartSettings = next;
    _persistPrefs(
      () => ParabolaBridge().setDefaultChartSettings(next.toWire()),
      persistToRust: persistToRust,
    );
  }

  void applyChartSettingsPreset(
    String presetId, {
    bool persistToRust = true,
  }) {
    final norm = presetId.trim().toLowerCase();
    final match = kChartSettingsPresets.where((p) => p.id == norm).firstOrNull;
    if (match != null) {
      _defaultChartSettings = match.settings;
    }
    _persistPrefs(
      () => ParabolaBridge().applyChartSettingsPreset(norm),
      persistToRust: persistToRust,
    );
  }

  void resetDefaultChartSettings({bool persistToRust = true}) {
    _defaultChartSettings = const DefaultChartSettingsConfig();
    _persistPrefs(
      () => ParabolaBridge().resetDefaultChartSettings(),
      persistToRust: persistToRust,
    );
  }

  void updateInvestigatorProfile(
    InvestigatorProfileConfig next, {
    bool persistToRust = true,
  }) {
    _investigatorProfile = next;
    KbLocalizer.ensureLoaded(next.effectiveLanguage);
    _persistPrefs(
      () => ParabolaBridge().setInvestigatorProfile(next.toWire()),
      persistToRust: persistToRust,
    );
  }

  void setActiveLanguage(String code, {bool persistToRust = true}) {
    final norm = normalizeLanguageCode(code);
    final sec = normalizeOptionalLanguageCode(_investigatorProfile.secondaryLanguage);
    final nextProfile = (sec != null && (norm == sec || norm == _investigatorProfile.primaryLanguage))
        ? _investigatorProfile.copyWith(activeLanguage: norm)
        : _investigatorProfile.copyWith(
            primaryLanguage: norm,
            activeLanguage: norm,
            clearSecondaryLanguage: sec == norm,
          );
    _investigatorProfile = nextProfile;
    KbLocalizer.ensureLoaded(nextProfile.effectiveLanguage);
    _persistPrefs(
      () => ParabolaBridge().setActiveLanguage(norm),
      persistToRust: persistToRust,
    );
  }

  void toggleActiveLanguage({bool persistToRust = true}) {
    if (!hasDualLanguageToggle) return;
    final primary = normalizeLanguageCode(_investigatorProfile.primaryLanguage);
    final sec = secondaryLanguageCode!;
    final nextLang = activeLanguageCode == primary ? sec : primary;
    _investigatorProfile = _investigatorProfile.copyWith(activeLanguage: nextLang);
    KbLocalizer.ensureLoaded(nextLang);
    _persistPrefs(
      () => ParabolaBridge().toggleSecondaryLanguage(),
      persistToRust: persistToRust,
    );
  }

  Map<String, dynamic>? createInvestigatorCase({
    required String displayName,
    String handle = '',
    String pronouns = '',
    String focusTradition = 'eclectic',
    String bio = '',
    String primaryLanguage = 'en',
    String? secondaryLanguage,
    Map<String, dynamic>? chart,
    DefaultChartSettingsConfig? chartSettings,
    bool persistToRust = true,
  }) {
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) return null;
    if (chartSettings != null) {
      _defaultChartSettings = chartSettings;
    }
    final normPrimary = normalizeLanguageCode(primaryLanguage);
    final rawSec = normalizeOptionalLanguageCode(secondaryLanguage);
    final normSec = (rawSec != null && rawSec != normPrimary) ? rawSec : null;
    KbLocalizer.ensureLoaded(normPrimary);
    if (persistToRust && _canPersistToRust) {
      final saved = ParabolaBridge().createInvestigatorCase({
        'display_name': cleanName,
        'handle': handle.trim(),
        'pronouns': pronouns.trim(),
        'focus_tradition': focusTradition.trim(),
        'bio': bio.trim(),
        'primary_language': normPrimary,
        'secondary_language': ?normSec,
        'chart': ?chart,
        if (chartSettings != null) 'chart_settings': chartSettings.toWire(),
      });
      if (saved != null) {
        if (saved['preferences'] is Map) {
          _applyRustPayload(
            (saved['preferences'] as Map).cast<String, dynamic>(),
          );
        }
        notifyListeners();
        return (saved['case'] as Map?)?.cast<String, dynamic>();
      }
    }
    final fallbackCaseId = chart != null
        ? 'investigator_${DateTime.now().millisecondsSinceEpoch}'
        : _investigatorProfile.caseId;
    _investigatorProfile = InvestigatorProfileConfig(
      displayName: cleanName,
      handle: handle.trim(),
      pronouns: pronouns.trim(),
      focusTradition: focusTradition.trim(),
      bio: bio.trim(),
      primaryLanguage: normPrimary,
      secondaryLanguage: normSec,
      activeLanguage: normPrimary,
      caseId: fallbackCaseId,
      chartId: chart != null ? 'natal_investigator' : _investigatorProfile.chartId,
      promptCompleted: true,
      welcomeCompleted: _investigatorProfile.welcomeCompleted,
    );
    notifyListeners();
    if (chart != null && fallbackCaseId != null) {
      return {
        'id': fallbackCaseId,
        'title': cleanName,
        'category': 'person',
        'tags': ['investigator', 'self', focusTradition],
        'primaryChart': chart,
      };
    }
    return null;
  }

  void dismissInvestigatorPrompt({bool persistToRust = true}) {
    _investigatorProfile =
        _investigatorProfile.copyWith(promptCompleted: true);
    _persistPrefs(
      () => ParabolaBridge().dismissInvestigatorPrompt(),
      persistToRust: persistToRust,
    );
  }

  /// Records that the first-install welcome tour has been seen or skipped.
  void markWelcomeCompleted({bool persistToRust = true}) {
    if (_investigatorProfile.welcomeCompleted) return;
    _investigatorProfile =
        _investigatorProfile.copyWith(welcomeCompleted: true);
    _persistPrefs(
      () => ParabolaBridge().setInvestigatorProfile(_investigatorProfile.toWire()),
      persistToRust: persistToRust,
    );
  }

  void updateWorkspacePreferences(
    WorkspacePreferencesConfig next, {
    bool persistToRust = true,
  }) {
    final normPos =
        next.tabBarPosition.trim().toLowerCase() == 'bottom' ? 'bottom' : 'top';
    final cleanTabs =
        next.savedTabs.where((t) => t.route.trim().isNotEmpty).take(40).toList();
    final clampedIdx =
        cleanTabs.isEmpty ? 0 : next.activeTabIndex.clamp(0, cleanTabs.length - 1);
    _workspacePreferences = next.copyWith(
      tabBarPosition: normPos,
      savedTabs: cleanTabs,
      activeTabIndex: clampedIdx,
    );
    _persistPrefs(
      () => ParabolaBridge()
          .setWorkspacePreferences(_workspacePreferences.toWire()),
      persistToRust: persistToRust,
    );
  }

  void setMultiTabEnabled(bool enabled, {bool persistToRust = true}) {
    _workspacePreferences =
        _workspacePreferences.copyWith(multiTabEnabled: enabled);
    _persistPrefs(
      () => ParabolaBridge().toggleMultiTab(enabled),
      persistToRust: persistToRust,
    );
  }

  void setMultiWindowEnabled(bool enabled, {bool persistToRust = true}) {
    _workspacePreferences =
        _workspacePreferences.copyWith(multiWindowEnabled: enabled);
    _persistPrefs(
      () => ParabolaBridge().toggleMultiWindow(enabled),
      persistToRust: persistToRust,
    );
  }

  void saveWorkspaceSession(
    List<SavedWorkspaceTabConfig> tabs,
    int activeTabIndex, {
    bool persistToRust = true,
  }) {
    final cleanTabs = tabs.take(40).toList();
    final clamped =
        cleanTabs.isEmpty ? 0 : activeTabIndex.clamp(0, cleanTabs.length - 1);
    _workspacePreferences = _workspacePreferences.copyWith(
      savedTabs: cleanTabs,
      activeTabIndex: clamped,
    );
    _persistPrefs(
      () => ParabolaBridge().saveWorkspaceSession(
        cleanTabs.map((t) => t.toWire()).toList(),
        clamped,
      ),
      persistToRust: persistToRust,
      notify: false,
    );
  }

  void setExposureLevel(String level, {bool persistToRust = true}) {
    final norm = WorkspacePreferencesConfig._sanitizeExposure(level);
    _workspacePreferences =
        _workspacePreferences.copyWith(exposureLevel: norm);
    _persistPrefs(
      () => ParabolaBridge()
          .setWorkspacePreferences(_workspacePreferences.toWire()),
      persistToRust: persistToRust,
    );
  }

  void togglePinnedFeature(
    PinnedFeatureRefConfig ref, {
    bool persistToRust = true,
  }) {
    final id = ref.id.trim();
    if (id.isEmpty) return;
    final list =
        List<PinnedFeatureRefConfig>.from(_workspacePreferences.pinnedDashboardFeatures);
    final idx = list.indexWhere((p) => p.id == id && p.targetArg == ref.targetArg);
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(PinnedFeatureRefConfig(
        id: id,
        kind: ref.kind,
        label: ref.label,
        targetArg: ref.targetArg,
      ));
    }
    _workspacePreferences =
        _workspacePreferences.copyWith(pinnedDashboardFeatures: list);
    _persistPrefs(
      () => ParabolaBridge()
          .setWorkspacePreferences(_workspacePreferences.toWire()),
      persistToRust: persistToRust,
    );
  }

  void recordRecentFeature(
    PinnedFeatureRefConfig ref, {
    bool persistToRust = true,
  }) {
    final id = ref.id.trim();
    if (id.isEmpty) return;
    final list = <PinnedFeatureRefConfig>[
      PinnedFeatureRefConfig(
        id: id,
        kind: ref.kind,
        label: ref.label,
        targetArg: ref.targetArg,
      ),
      ..._workspacePreferences.recentDashboardFeatures
          .where((p) => !(p.id == id && p.targetArg == ref.targetArg)),
    ].take(12).toList();
    _workspacePreferences =
        _workspacePreferences.copyWith(recentDashboardFeatures: list);
    _persistPrefs(
      () => ParabolaBridge()
          .setWorkspacePreferences(_workspacePreferences.toWire()),
      persistToRust: persistToRust,
    );
  }

  void updateChartOverlays(
    ChartOverlayPreferencesConfig overlays, {
    bool persistToRust = true,
  }) {
    updateDefaultChartSettings(
      _defaultChartSettings.copyWith(chartOverlays: overlays),
      persistToRust: persistToRust,
    );
  }

  void setUserLocationConfig(
    DetectedUserLocationConfig location, {
    bool notify = true,
  }) {
    _userLocation = location;
    if (notify) notifyListeners();
  }

  void resetForTest() {
    _activeTheme = kCupertinoMidnightPalette;
    _themes = List<ParabolaThemePalette>.from(kBuiltinThemes);
    _customThemes = const [];
    _accessibility = const AccessibilityConfig();
    _knowledgeLenses = const KnowledgeLensConfig();
    _unlockedExperiments = const [];
    _timelineActivityLenses = List<String>.from(kDefaultTimelineActivityLenses);
    _chartAppearance = const ChartAppearanceConfig();
    _defaultChartSettings = const DefaultChartSettingsConfig();
    _investigatorProfile = const InvestigatorProfileConfig();
    _workspacePreferences = const WorkspacePreferencesConfig();
    _userLocation = null;
    _knowledgeRevision = 0;
    _developerOptionsEnabled = false;
    cycleMapConfirmed = false;
    _contrast = ThemeContrastSummary.computeLocal(kCupertinoMidnightPalette);
    _syncedFromRust = false;
    recentAnnouncements.clear();
    notifyListeners();
  }
}

/// Dynamic design tokens resolved from the active [AppThemeController] palette.
class AppTheme {
  static ParabolaThemePalette get palette =>
      AppThemeController.instance.effectiveTheme;

  static Color get background => palette.background;
  static Color get appBarSurface => palette.appBarSurface;
  static Color get surface => palette.surface;
  static Color get surfaceHighlight => palette.surfaceHighlight;
  static Color get primary => palette.primary;

  /// Accent for coloured *text*; equals [primary] in dark themes. Use this
  /// instead of [primary] inside `TextStyle`/`foregroundColor` on labels.
  static Color get primaryText => palette.primaryText;
  static Color get secondary => palette.secondary;
  static Color get text => palette.text;
  static Color get textMuted => palette.textMuted;
  static Color get gold => palette.gold;
  static Color get warning => palette.warning;
  static Color get error => palette.error;
  static Color get success => palette.success;
  static Color get border => palette.border;
  static bool get isDark => palette.isDark;
  static double get cornerRadius => palette.cornerRadius;
  static bool get isLiquidGlass => palette.surfaceStyle == 'liquid_glass';
  static bool get isHeavyFrosted => palette.surfaceStyle == 'heavy_frosted';
  static bool get isGlassTheme => isLiquidGlass || isHeavyFrosted;
  static bool get isHackerTheme => palette.surfaceStyle == 'hacker_terminal';

  // ── Material 3 tonal surface ladder ───────────────────────────────────────
  // Five steps derived from the active palette so every surface shares one
  // ladder instead of inventing its own shade.

  static Color get toneLowest => isDark ? background : Colors.white;
  static Color get toneLow => isDark
      ? Color.lerp(background, surface, 0.55)!
      : Color.lerp(Colors.white, background, 0.34)!;
  static Color get tone => surface;
  static Color get toneHigh => isDark
      ? surfaceHighlight
      : Color.lerp(background, surfaceHighlight, 0.55)!;
  static Color get toneHighest => isDark
      ? Color.lerp(surfaceHighlight, Colors.white, 0.06)!
      : surfaceHighlight;

  /// Gentle top-lit surface gradient. Deliberately low-contrast: it should
  /// read as a material, not as a decoration.
  static LinearGradient get cardGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(tone, toneHigh, isDark ? 0.55 : 0.9)!,
          tone,
        ],
      );

  static LinearGradient get panelGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [toneHigh, tone],
        stops: const [0.0, 0.9],
      );

  /// Hero gradient: a whisper of the accent over the tonal ladder.
  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(toneHigh, primary, isDark ? 0.10 : 0.06)!,
          Color.lerp(tone, primary, isDark ? 0.03 : 0.02)!,
        ],
      );

  /// Soft, colour-tinted ambient shadow plus a hairline highlight — the
  /// Material 3 "gentle depth" pair.
  static List<BoxShadow> get shadowSoft => isDark
      ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.035),
            blurRadius: 1,
            offset: const Offset(0, -1),
          ),
        ]
      : [
          BoxShadow(
            color: primary.withValues(alpha: 0.07),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ];

  static List<BoxShadow> get shadowRaised => isDark
      ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.05),
            blurRadius: 1,
            offset: const Offset(0, -1),
          ),
        ]
      : [
          BoxShadow(
            color: primary.withValues(alpha: 0.10),
            blurRadius: 34,
            offset: const Offset(0, 16),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ];

  static BorderSide get cardBorderSide => BorderSide(
        color: border.withValues(alpha: isDark ? 0.55 : 0.7),
        width: AppSpace.hairline,
      );

  static Color get onPrimary => _bestOn(primary);

  static Color get onSecondary => _bestOn(secondary);

  /// White or near-black, whichever reads better on [bg]. Flutter's brightness
  /// guess picks white on mid blues (#0A84FF: 3.6:1, below WCAG's 4.5:1).
  static Color _bestOn(Color bg) {
    const ink = Color(0xFF0A0B0E);
    final l = bg.computeLuminance();
    return (1.05 / (l + 0.05)) >= ((l + 0.05) / (ink.computeLuminance() + 0.05))
        ? Colors.white
        : ink;
  }

  static bool get useAspectDashPatterns =>
      palette.useAspectDashPatterns ||
      AppThemeController.instance.accessibility.alwaysShowAspectPatterns;

  static List<Color> get zodiacColors => palette.zodiacElementColors;
  static Color aspectColor(String aspectName) => palette.aspectColor(aspectName);

  /// Alias preserved for compatibility with callers expecting darkTheme.
  static ThemeData get darkTheme => themeData;

  static ThemeData get themeData {
    final p = palette;
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final liquid = p.surfaceStyle == 'liquid_glass';
    final heavyFrost = p.surfaceStyle == 'heavy_frosted';
    final hacker = p.surfaceStyle == 'hacker_terminal';

    final subtleBorder = liquid
        ? Colors.white.withValues(alpha: 0.28)
        : heavyFrost
            ? Colors.white.withValues(alpha: 0.78)
            : hacker
                ? p.primary.withValues(alpha: 0.42)
                : p.border.withValues(alpha: p.isDark ? 0.55 : 0.78);
    final hv = AppThemeController.instance.highVisibilityActive;
    final cardBorderSide = BorderSide(
      color: hv ? p.border : subtleBorder,
      width: hv
          ? 2.0
          : p.surfaceStyle == 'flat_high_contrast'
              ? 1.5
              : (liquid ? 1.15 : (heavyFrost || hacker ? 1.1 : 0.85)),
    );
    final cardSurfaceColor = liquid
        ? p.surface.withValues(alpha: 0.62)
        : heavyFrost
            ? p.surface.withValues(alpha: 0.72)
            : p.surface;

    // Material 3 scheme seeded from the palette accent, then pinned back to
    // the palette's own brand roles. This gives every theme the full tonal
    // ladder (surface containers, outlineVariants, inverse roles) that M3
    // widgets and gradients rely on, without replacing the house palette.
    // Keep the scheme ladder in sync with `AppTheme.tone*`.
    final ladder = <Color>[toneLowest, toneLow, tone, toneHigh, toneHighest];
    final scheme = ColorScheme.fromSeed(
      seedColor: p.primary,
      brightness: brightness,
      primary: p.primary,
      onPrimary: onPrimary,
      secondary: p.secondary,
      onSecondary: onSecondary,
      error: p.error,
      onError: ThemeData.estimateBrightnessForColor(p.error) == Brightness.dark
          ? Colors.white
          : Colors.black,
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.textMuted,
      outline: subtleBorder,
      outlineVariant: p.border.withValues(alpha: p.isDark ? 0.32 : 0.46),
      surfaceContainerLowest: ladder[0],
      surfaceContainerLow: ladder[1],
      surfaceContainer: ladder[2],
      surfaceContainerHigh: ladder[3],
      surfaceContainerHighest: ladder[4],
    );

    const monoFallback = [
      'JetBrains Mono',
      'Fira Code',
      'SF Mono',
      'Roboto Mono',
      'monospace',
    ];

    /// Explicit compact type ramp (see `AppText.compactRamp`). Sizes are
    /// declared here so `Theme.of(context).textTheme` — and every widget that
    /// relies on it — stops falling back to Material defaults.
    final baseTextTheme = TextTheme(
      displayLarge: TextStyle(
        fontSize: 40,
        color: p.text,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
        height: 1.1,
      ),
      displayMedium: TextStyle(
        fontSize: 34,
        color: p.text,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.1,
      ),
      displaySmall: TextStyle(
        fontSize: 28,
        color: p.text,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.12,
      ),
      headlineLarge: TextStyle(
        fontSize: 24,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.18,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.2,
      ),
      headlineSmall: TextStyle(
        fontSize: 20,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        height: 1.2,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        color: p.text,
        fontWeight: FontWeight.w700,
        letterSpacing: hacker ? 0.4 : -0.3,
        fontFamily: hacker ? 'monospace' : null,
        fontFamilyFallback: hacker ? monoFallback : null,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: hacker ? 0.2 : -0.15,
        fontFamily: hacker ? 'monospace' : null,
        fontFamilyFallback: hacker ? monoFallback : null,
      ),
      titleSmall: TextStyle(
        fontSize: 15,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        color: p.text,
        height: 1.35,
        fontFamilyFallback: hacker ? monoFallback : null,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        color: p.textMuted,
        height: 1.35,
        fontFamilyFallback: hacker ? monoFallback : null,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        color: p.textMuted,
        height: 1.3,
      ),
      labelLarge: TextStyle(
        fontSize: 15,
        color: p.text,
        fontWeight: FontWeight.w600,
        fontFamily: hacker ? 'monospace' : null,
        fontFamilyFallback: hacker ? monoFallback : null,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        color: p.text,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        color: p.textMuted,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    );

    final appBarBg = liquid
        ? p.appBarSurface.withValues(alpha: 0.68)
        : heavyFrost
            ? p.appBarSurface.withValues(alpha: 0.76)
            : (p.surfaceStyle == 'apple_frosted'
                ? p.appBarSurface.withValues(alpha: p.isDark ? 0.92 : 0.94)
                : p.appBarSurface);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      // Cupertino everywhere: `.adaptive` controls (switches, sliders,
      // spinners, checkboxes) and back chevrons take their iOS form on every
      // OS. Desktop maps to macOS so text selection stays mouse-friendly.
      platform: switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia =>
          TargetPlatform.iOS,
        _ => TargetPlatform.macOS,
      },
      // Varela Round on every OS by default; 'system' uses each platform's
      // own font. Hacker keeps its monospace. Intel One Mono is the optional
      // reading typeface.
      fontFamily: switch (AppThemeController.instance.accessibility.readingFont) {
        'intel_one_mono' => 'IntelOneMono',
        'system' => null,
        _ => hacker ? null : 'VarelaRound',
      },
      // High visibility: full-size tap targets and a strong focus ring.
      materialTapTargetSize:
          hv ? MaterialTapTargetSize.padded : null,
      visualDensity: hv ? VisualDensity.standard : null,
      focusColor: hv ? p.primary.withValues(alpha: 0.45) : null,
      iconTheme: hv ? IconThemeData(color: p.text, size: 26) : null,
      // iOS gives tap feedback as a brief tint, not a ripple.
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: p.text.withValues(alpha: p.isDark ? 0.10 : 0.07),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: p.primary,
        scaffoldBackgroundColor: p.background,
        barBackgroundColor: appBarBg,
      ),
      scaffoldBackgroundColor: p.background,
      primaryColor: p.primary,
      cardColor: cardSurfaceColor,
      dividerColor: subtleBorder,
      colorScheme: scheme,
      extensions: [p],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: baseTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: p.text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        iconTheme: IconThemeData(color: p.text),
        shape: Border(
          bottom: BorderSide(
            color: subtleBorder,
            width: hacker ? 1.0 : 0.7,
          ),
        ),
        titleTextStyle: TextStyle(
          color: p.text,
          fontWeight: FontWeight.w600,
          letterSpacing: hacker ? 1.1 : -0.2,
          fontSize: AppText.compactRamp['title'],
          fontFamily: hacker ? 'monospace' : null,
          fontFamilyFallback: hacker ? monoFallback : null,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardSurfaceColor,
        surfaceTintColor: Colors.transparent,
        elevation: p.isDark ? 0 : (heavyFrost ? 0.2 : 0.4),
        shadowColor: Colors.black.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.cornerRadius),
          side: cardBorderSide,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.sheetBorder,
          side: cardBorderSide,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: p.primary,
        labelColor: p.isDark ? p.secondary : p.primaryText,
        unselectedLabelColor: p.textMuted,
        dividerColor: subtleBorder,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: hacker
            ? p.surface
            : (p.isDark ? p.surfaceHighlight : cardSurfaceColor),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: TextStyle(color: p.textMuted, fontSize: 13),
        labelStyle: TextStyle(color: p.textMuted, fontSize: 13),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
              hacker ? p.cornerRadius : AppRadius.control),
          borderSide: cardBorderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
              hacker ? p.cornerRadius : AppRadius.control),
          borderSide: BorderSide(color: p.primary, width: hacker ? 1.8 : 1.6),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(hacker ? p.cornerRadius : 12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          side: cardBorderSide,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(hacker ? p.cornerRadius : 12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.isDark ? p.secondary : p.primaryText,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return p.isDark ? const Color(0xFFD1D1D6) : const Color(0xFFFFFFFF);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.success;
          return p.surfaceHighlight;
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceHighlight,
        selectedColor: p.primary.withValues(alpha: p.isDark ? 0.28 : 0.16),
        side: cardBorderSide,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: TextStyle(color: p.text, fontSize: 11),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceHighlight,
        contentTextStyle: TextStyle(color: p.text, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: cardBorderSide,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: cardBorderSide,
        ),
      ),
      dividerTheme: DividerThemeData(
          color: hv ? p.border : subtleBorder, thickness: hv ? 1.5 : 0.7),
    );
  }
}

/// Resolves a human-readable chart title from route/case argument maps,
/// never returning blank strings or placeholder dashes (`—`).
String resolveChartTitle(
  Map<String, dynamic>? data, {
  String fallback = 'Chart',
}) {
  if (data == null) return fallback;
  const candidateKeys = [
    'chartTitle',
    'label',
    'name',
    'title',
    'caseTitle',
    'id',
  ];
  for (final key in candidateKeys) {
    final raw = data[key];
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty &&
          trimmed != '—' &&
          trimmed != '-' &&
          trimmed != '–') {
        return trimmed;
      }
    }
  }
  return fallback;
}

/// Compact icon+label menu row styled with [AppTheme.text].
PopupMenuItem<String> themedMenuItem({
  Key? key,
  required String value,
  required IconData icon,
  required Color iconColor,
  required String label,
}) {
  return PopupMenuItem<String>(
    key: key,
    value: value,
    child: ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: iconColor),
      title: Text(label, style: TextStyle(color: AppTheme.text)),
    ),
  );
}

/// iOS scrolling on every OS: rubber-band bounce, no Material glow/stretch.
class ParabolaScrollBehavior extends MaterialScrollBehavior {
  const ParabolaScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: RangeMaintainingScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

// Localized display names for built-in palettes and wallpapers; custom ones keep their own text.
String localizedPaletteName(AppLocalizations l, ParabolaThemePalette p) => switch (p.id) {
      'cupertino_dark' => l.setPalCupertinoDarkName,
      'cupertino_light' => l.setPalCupertinoLightName,
      'colorblind_okabe_ito' => l.setPalColorblindOkabeItoName,
      'high_contrast_aaa' => l.setPalHighContrastAaaName,
      'obsidian_classic' => l.setPalObsidianClassicName,
      'liquid_glass' => l.setPalLiquidGlassName,
      'frosted_glass' => l.setPalFrostedGlassName,
      'neon_hacker' => l.setPalNeonHackerName,
      'kawaii_blossom' => l.setPalKawaiiBlossomName,
      'gentle_violet' => l.setPalGentleVioletName,
      'lilac_haze' => l.setPalLilacHazeName,
      'lilac_night' => l.setPalLilacNightName,
      'sage_garden' => l.setPalSageGardenName,
      'ocean_depths' => l.setPalOceanDepthsName,
      'desert_dawn' => l.setPalDesertDawnName,
      'ember_noir' => l.setPalEmberNoirName,
      _ => p.name,
    };

String localizedPaletteSubtitle(AppLocalizations l, ParabolaThemePalette p) => switch (p.id) {
      'cupertino_dark' => l.setPalCupertinoDarkSub,
      'cupertino_light' => l.setPalCupertinoLightSub,
      'colorblind_okabe_ito' => l.setPalColorblindOkabeItoSub,
      'high_contrast_aaa' => l.setPalHighContrastAaaSub,
      'obsidian_classic' => l.setPalObsidianClassicSub,
      'liquid_glass' => l.setPalLiquidGlassSub,
      'frosted_glass' => l.setPalFrostedGlassSub,
      'neon_hacker' => l.setPalNeonHackerSub,
      'kawaii_blossom' => l.setPalKawaiiBlossomSub,
      'gentle_violet' => l.setPalGentleVioletSub,
      'lilac_haze' => l.setPalLilacHazeSub,
      'lilac_night' => l.setPalLilacNightSub,
      'sage_garden' => l.setPalSageGardenSub,
      'ocean_depths' => l.setPalOceanDepthsSub,
      'desert_dawn' => l.setPalDesertDawnSub,
      'ember_noir' => l.setPalEmberNoirSub,
      _ => p.subtitle,
    };

String localizedWallpaperTitle(AppLocalizations l, ChartWallpaperPreset w) => switch (w.id) {
      'none' => l.setWpNone,
      'deep_sky' => l.setWpDeepSky,
      'galactic_center' => l.setWpGalacticCenter,
      'lunar_eclipse' => l.setWpLunarEclipse,
      'solar_eclipse' => l.setWpSolarEclipse,
      'saturn' => l.setWpSaturn,
      'earth_orbit' => l.setWpEarthOrbit,
      'desert_joshua_tree' => l.setWpDesertJoshuaTree,
      'canyon_grand_canyon' => l.setWpCanyonGrandCanyon,
      'star_trails_arches' => l.setWpStarTrailsArches,
      'lake_mcdonald' => l.setWpLakeMcdonald,
      'prairie_glacier' => l.setWpPrairieGlacier,
      'moonset_yellowstone' => l.setWpMoonsetYellowstone,
      'aurora_moon_glacier_bay' => l.setWpAuroraMoonGlacierBay,
      'aurora_boreal_forest' => l.setWpAuroraBorealForest,
      'midnight_aurora' => l.setWpMidnightAurora,
      _ => w.title,
    };

String localizedWallpaperSubtitle(AppLocalizations l, ChartWallpaperPreset w) => switch (w.id) {
      'none' => l.setWpNoneSub,
      'solar_eclipse' => l.setWpSolarEclipseSub,
      'midnight_aurora' => l.setWpMidnightAuroraSub,
      _ => w.subtitle, // proper names and image credits stay as they are
    };
