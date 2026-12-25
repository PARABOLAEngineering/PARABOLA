import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../chart/glyph_emoji_pack.dart';
import '../chart/glyph_style.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import 'liquid_glass.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import 'app_feedback.dart';

Directory resolveLocalVaultRoot() {
  final custom = Platform.environment['PARABOLA_VAULT_DIR']?.trim() ?? '';
  if (custom.isNotEmpty) {
    if (custom.endsWith('/cases') || custom.endsWith('\\cases')) {
      return Directory(custom).parent;
    }
    return Directory(custom);
  }
  if (Directory('PARABOLA_VAULT').existsSync()) {
    return Directory('PARABOLA_VAULT');
  }
  if (Directory('../PARABOLA_VAULT').existsSync()) {
    return Directory('../PARABOLA_VAULT');
  }
  final home = Platform.environment['HOME']?.trim() ?? '';
  if (home.isNotEmpty) {
    final legacy = Directory('$home/.parabola_vault');
    if (legacy.existsSync()) return legacy;
  }
  if (Platform.isMacOS && home.isNotEmpty) {
    return Directory('$home/Library/Application Support/PARABOLA_VAULT');
  }
  if (Platform.isWindows) {
    final localApp = (Platform.environment['LOCALAPPDATA']?.trim() ?? '').isNotEmpty
        ? Platform.environment['LOCALAPPDATA']!.trim()
        : (Platform.environment['USERPROFILE']?.trim() ?? '.');
    return Directory('$localApp\\PARABOLA_VAULT');
  }
  final xdg = Platform.environment['XDG_DATA_HOME']?.trim() ?? '';
  if (xdg.isNotEmpty) {
    return Directory('$xdg/PARABOLA_VAULT');
  }
  if (home.isNotEmpty) {
    return Directory('$home/.local/share/PARABOLA_VAULT');
  }
  return Directory('PARABOLA_VAULT');
}

Directory resolveLocalVaultCasesDir() {
  final custom = Platform.environment['PARABOLA_VAULT_DIR']?.trim() ?? '';
  if (custom.isNotEmpty) {
    if (custom.endsWith('/cases') || custom.endsWith('\\cases')) {
      return Directory(custom);
    }
    return Directory('$custom/cases');
  }
  final root = resolveLocalVaultRoot();
  final sep = Platform.pathSeparator;
  return Directory('${root.path}${sep}cases');
}

File? resolveWallpaperFile(String? rawPath) {
  final path = rawPath?.trim() ?? '';
  if (path.isEmpty) return null;
  final direct = File(path);
  if (direct.isAbsolute && direct.existsSync()) return direct;

  final sep = Platform.pathSeparator;
  final localRoot = resolveLocalVaultRoot().path;
  final candidates = <String>[
    '$localRoot$sep$path',
    'PARABOLA_VAULT/$path',
    '../PARABOLA_VAULT/$path',
    path,
  ];
  for (final c in candidates) {
    final f = File(c);
    if (f.existsSync()) return f;
  }
  return null;
}

class ChartWallpaperBackdrop extends StatelessWidget {
  final ChartAppearanceConfig appearance;
  final Widget child;

  const ChartWallpaperBackdrop({
    super.key,
    required this.appearance,
    required this.child,
  });

  static Widget _ambientGradientLayer({
    required List<Color> linearColors,
    required Alignment radialCenter,
    required List<Color> radialColors,
    required Widget child,
  }) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: linearColors,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: radialCenter,
                    radius: 1.05,
                    colors: radialColors,
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }

  static Widget _fallbackGradientBox({
    List<Color> colors = const [Color(0xFF0B1528), Color(0xFF1F2B47)],
  }) =>
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
      );

  /// Wallpapers are stored at 4K for wall-sized windows; decode only what this
  /// window can show, so a phone does not hold a 4K bitmap.
  static ImageProvider _sharpFor(BuildContext context, ImageProvider image) {
    // Steps of 512, so dragging a window edge does not decode again every frame.
    final px = (MediaQuery.sizeOf(context).longestSide *
                MediaQuery.devicePixelRatioOf(context) /
                512)
            .ceil() *
        512;
    return ResizeImage(image,
        width: px, height: px, policy: ResizeImagePolicy.fit);
  }

  @override
  Widget build(BuildContext context) {
    if (!appearance.hasWallpaper) {
      if (AppTheme.isLiquidGlass) {
        return _ambientGradientLayer(
          linearColors: const [
            Color(0xFF06101E),
            Color(0xFF0C223F),
            Color(0xFF132D52),
            Color(0xFF0A1426),
          ],
          radialCenter: const Alignment(-0.55, -0.45),
          radialColors: const [
            Color(0x1C5AC8FA),
            Color(0x14BF5AF2),
            Colors.transparent,
          ],
          child: child,
        );
      }
      if (AppTheme.isHeavyFrosted) {
        return _ambientGradientLayer(
          linearColors: const [
            Color(0xFFE7F0FA),
            Color(0xFFD7E6F7),
            Color(0xFFE3E0F5),
            Color(0xFFD9EAF5),
          ],
          radialCenter: const Alignment(0.55, -0.5),
          radialColors: const [
            Color(0x38FFFFFF),
            Color(0x1C7EC8FF),
            Colors.transparent,
          ],
          child: child,
        );
      }
      if (AppTheme.isHackerTheme) {
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _HackerMatrixGridPainter(
                    accentColor: AppTheme.primary,
                    backgroundColor: AppTheme.background,
                  ),
                ),
              ),
            ),
            child,
          ],
        );
      }
      return child;
    }

    Widget backdropLayer;
    if (appearance.wallpaperKind == 'custom_file') {
      final f = resolveWallpaperFile(appearance.customWallpaperPath);
      backdropLayer = f != null
          ? Image(
              image: _sharpFor(context, FileImage(f)),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallbackGradientBox(),
            )
          : _fallbackGradientBox();
    } else if (appearance.wallpaperPresetId == 'midnight_aurora') {
      backdropLayer = _fallbackGradientBox(
        colors: const [
          Color(0xFF091324),
          Color(0xFF153252),
          Color(0xFF281C48),
          Color(0xFF0D1420),
        ],
      );
    } else {
      final asset = appearance.resolvedPresetAsset;
      backdropLayer = (asset != null && asset.isNotEmpty)
          ? Image(
              image: _sharpFor(context, AssetImage(asset)),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallbackGradientBox(
                colors: const [Color(0xFF0B1021), Color(0xFF1F2A44)],
              ),
            )
          : const SizedBox.shrink();
    }

    final scrimColor = AppTheme.isDark
        ? Colors.black.withValues(alpha: appearance.wallpaperDim.clamp(0.0, 0.85))
        : Colors.white
            .withValues(alpha: (appearance.wallpaperDim * 0.72).clamp(0.0, 0.7));

    return Stack(
      children: [
        Positioned.fill(
          key: const Key('chart_wallpaper_layer'),
          child: IgnorePointer(child: backdropLayer),
        ),
        Positioned.fill(
          child: IgnorePointer(child: ColoredBox(color: scrimColor)),
        ),
        child,
      ],
    );
  }
}

class _HackerMatrixGridPainter extends CustomPainter {
  final Color accentColor;
  final Color backgroundColor;

  const _HackerMatrixGridPainter({
    required this.accentColor,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.25),
        radius: 1.05,
        colors: [
          Color.lerp(backgroundColor, accentColor, 0.08)!,
          backgroundColor,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final gridPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.055)
      ..strokeWidth = 0.7;
    const step = 28.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _HackerMatrixGridPainter old) =>
      old.accentColor != accentColor || old.backgroundColor != backgroundColor;
}

/// Circular iOS frosted-glass frame wrapping a chart wheel over custom wallpapers or glass themes.
class FrostedWheelFrame extends StatelessWidget {
  final bool enabled;
  final double blurSigma;
  final double wheelSize;
  final Color? borderColor;
  final bool isSquare;
  final Widget child;

  const FrostedWheelFrame({
    super.key,
    required this.enabled,
    required this.blurSigma,
    required this.wheelSize,
    this.borderColor,
    this.isSquare = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final liquid = AppTheme.isLiquidGlass;
    final heavyFrost = AppTheme.isHeavyFrosted;
    final active = enabled || liquid || heavyFrost;
    if (!active) return child;
    final baseSigma = blurSigma.clamp(0.0, 28.0);
    final sigma = (liquid || heavyFrost)
        ? baseSigma.clamp(8.0, 14.0)
        : baseSigma.clamp(0.0, 18.0);
    final rimColor = liquid
        ? AppTheme.border.withValues(alpha: 0.45)
        : heavyFrost
            ? AppTheme.border.withValues(alpha: 0.65)
            : (borderColor ?? (AppTheme.isDark ? Colors.white : Colors.black))
                .withValues(alpha: AppTheme.isDark ? 0.22 : 0.12);
    final boxShape = isSquare ? BoxShape.rectangle : BoxShape.circle;
    final boxRadius =
        isSquare ? BorderRadius.circular(AppRadius.card) : null;

    // Liquid Glass: real rim refraction instead of a plain frosted slab.
    if (liquid) {
      return SizedBox(
        key: const Key('chart_wheel_frosted_frame'),
        width: wheelSize,
        height: wheelSize,
        child: LiquidGlassSurface(
          borderRadius:
              BorderRadius.circular(isSquare ? AppRadius.card : 999),
          blurSigma: 22,
          refraction: 16,
          band: 20,
          specular: 0.5,
          tint: AppTheme.background,
          tintAmount: 0.10,
          edgeLight: 0.03,
          shadow: AppTheme.shadowRaised,
          child: child,
        ),
      );
    }

    Widget clipShape(Widget w) => isSquare
        ? ClipRRect(
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: w,
          )
        : ClipOval(
            clipBehavior: Clip.antiAlias,
            child: w,
          );

    // Keep BackdropFilter purely in an under-layer Stack child so vector
    // CustomPaint lines inside `child` never suffer saveLayer bitmap tearing
    // when resized or zoomed inside ChartZoomResizeFrame.
    final frostedUnderlay = clipShape(
      BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (liquid)
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: boxShape,
                  borderRadius: boxRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppTheme.background.withValues(alpha: 0.26),
                      AppTheme.background.withValues(alpha: 0.18),
                      AppTheme.background.withValues(alpha: 0.30),
                    ],
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: boxShape,
                    borderRadius: boxRadius,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.045),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.42],
                    ),
                  ),
                ),
              ),
            if (heavyFrost)
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: boxShape,
                  borderRadius: boxRadius,
                  color: AppTheme.surface.withValues(alpha: 0.26),
                ),
              ),
          ],
        ),
      ),
    );

    final content = Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(child: frostedUnderlay),
        ),
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: boxShape,
                borderRadius: boxRadius,
                border: Border.all(
                  color: rimColor,
                  width: 1.1,
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Container(
      key: const Key('chart_wheel_frosted_frame'),
      width: wheelSize,
      height: wheelSize,
      decoration: BoxDecoration(
        shape: boxShape,
        borderRadius: boxRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppTheme.isDark ? 0.42 : 0.14),
            blurRadius: 18,
            spreadRadius: 0,
          ),
        ],
      ),
      child: clipShape(content),
    );
  }
}

class IosNavItem {
  final Key? key;
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const IosNavItem({
    this.key,
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

/// Translucent Apple HIG frosted bottom tab bar supporting compact phones and wide desktops.
class IosFrostedNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<IosNavItem> items;

  const IosFrostedNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.palette;
    final liquid = AppTheme.isLiquidGlass;
    final heavyFrost = AppTheme.isHeavyFrosted;
    final hacker = AppTheme.isHackerTheme;
    final sigma = liquid ? 26.0 : (heavyFrost ? 24.0 : 18.0);
    final surfaceBg = liquid
        ? p.appBarSurface.withValues(alpha: 0.62)
        : heavyFrost
            ? p.appBarSurface.withValues(alpha: 0.72)
            : p.appBarSurface.withValues(alpha: p.isDark ? 0.84 : 0.88);
    final barBorder = liquid
        ? Colors.white.withValues(alpha: 0.26)
        : heavyFrost
            ? Colors.white.withValues(alpha: 0.82)
            : hacker
                ? p.primary.withValues(alpha: 0.45)
                : p.border.withValues(alpha: p.isDark ? 0.55 : 0.72);
    final activeColor = p.isDark ? p.secondary : p.primaryText;

    final touch = AppDensity.isTouch(context);
    final barContent = SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: AppBarMetrics.navBarMaxWidth),
          child: ConstrainedBox(
            // Minimum, never fixed: large text must be able to grow the bar
            // instead of clipping.
            constraints: BoxConstraints(
              minHeight: touch
                  ? AppBarMetrics.navBar
                  : AppBarMetrics.navBar - 8,
            ),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    // The visible text is the label; naming it here too reads it twice.
                    child: Semantics(
                      selected: currentIndex == i,
                      button: true,
                      child: InkWell(
                        key: items[i].key,
                        onTap: () => onTap(i),
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedContainer(
                                duration: AppMotion.respect(
                                    AppThemeController.instance.reduceMotionActive,
                                    AppMotion.base),
                                curve: AppMotion.curveState,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  gradient: currentIndex == i
                                      ? LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            activeColor.withValues(alpha: 0.26),
                                            activeColor.withValues(alpha: 0.14),
                                          ],
                                        )
                                      : null,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.chip),
                                  boxShadow: currentIndex == i
                                      ? [
                                          BoxShadow(
                                            color:
                                                activeColor.withValues(alpha: 0.22),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Icon(
                                  currentIndex == i
                                      ? items[i].activeIcon
                                      : items[i].icon,
                                  size: touch ? 24 : 21,
                                  color: currentIndex == i
                                      ? activeColor
                                      : AppTheme.textMuted,
                                ),
                              ),
                              const SizedBox(height: AppSpace.iconGap),
                              Text(
                                items[i].label,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.micro(context).copyWith(
                                  color: currentIndex == i
                                      ? activeColor
                                      : AppTheme.textMuted,
                                  fontWeight: currentIndex == i
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (liquid) {
      return RepaintBoundary(
        child: LiquidGlassSurface(
          key: const Key('parabola_bottom_nav_glass'),
          blurSigma: 26,
          refraction: 18,
          band: 22,
          specular: 0.65,
          tint: p.appBarSurface,
          tintAmount: 0.30,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
          shadow: const [],
          child: barContent,
        ),
      );
    }

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: Container(
          decoration: BoxDecoration(
            color: surfaceBg,
            border: Border(
              top: BorderSide(
                color: barBorder,
                width: (liquid || heavyFrost || hacker) ? 1.0 : 0.7,
              ),
            ),
          ),
          child: barContent,
        ),
      ),
    );
  }
}

/// Apple HIG inset-grouped list container with subtle border and hairline dividers.
class IosGroupedCard extends StatelessWidget {
  final String? header;
  final List<Widget> children;

  const IosGroupedCard({
    super.key,
    this.header,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.palette;
    final liquid = AppTheme.isLiquidGlass;
    final heavyFrost = AppTheme.isHeavyFrosted;
    final hacker = AppTheme.isHackerTheme;
    final cardColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i + 1 < children.length)
            Divider(
              height: 0.7,
              indent: 52,
              color: liquid
                  ? Colors.white.withValues(alpha: 0.16)
                  : hacker
                      ? p.primary.withValues(alpha: 0.24)
                      : p.border.withValues(alpha: 0.45),
            ),
        ],
      ],
    );

    Widget frostedShell({
      required double sigma,
      required BoxDecoration decoration,
    }) =>
        ClipRRect(
          borderRadius: BorderRadius.circular(p.cornerRadius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: DecoratedBox(
              decoration: decoration,
              child: Material(
                color: Colors.transparent,
                child: cardColumn,
              ),
            ),
          ),
        );

    Widget solidShell({
      required Color color,
      required BorderSide side,
    }) =>
        Material(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.cornerRadius),
            side: side,
          ),
          clipBehavior: Clip.antiAlias,
          child: cardColumn,
        );

    final Widget cardBody;
    if (liquid) {
      cardBody = RepaintBoundary(
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(p.cornerRadius),
          blurSigma: 22,
          refraction: 12,
          band: 16,
          specular: 0.45,
          tint: p.surface,
          tintAmount: 0.30,
          shadow: AppTheme.shadowRaised,
          child: Material(
            color: Colors.transparent,
            child: cardColumn,
          ),
        ),
      );
    } else if (heavyFrost) {
      cardBody = frostedShell(
        sigma: 20,
        decoration: BoxDecoration(
          color: p.surface.withValues(alpha: 0.66),
          borderRadius: BorderRadius.circular(p.cornerRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.72),
            width: 1.1,
          ),
        ),
      );
    } else if (hacker) {
      cardBody = Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(p.cornerRadius),
          boxShadow: [
            BoxShadow(
              color: p.primary.withValues(alpha: 0.12),
              blurRadius: 12,
              spreadRadius: 0,
            ),
          ],
        ),
        child: solidShell(
          color: p.surface,
          side: BorderSide(
            color: p.primary.withValues(alpha: 0.42),
            width: 1.1,
          ),
        ),
      );
    } else {
      final radius = BorderRadius.circular(p.cornerRadius);
      cardBody = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppTheme.shadowSoft,
        ),
        child: Material(
          color: p.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: AppTheme.cardBorderSide,
          ),
          child: Ink(
            decoration: BoxDecoration(
              gradient: p.isDark ? AppTheme.cardGradient : null,
              borderRadius: radius,
            ),
            child: cardColumn,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null && header!.isNotEmpty)
          Semantics(header: true, child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            child: Text(
              semanticsLabel: header,
              header!.toUpperCase(),
              style: TextStyle(
                color: hacker ? p.primary : AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: hacker ? 1.2 : 0.8,
                fontFamily: hacker ? 'monospace' : null,
              ),
            ),
          )),
        cardBody,
      ],
    );
  }
}

class IosGroupedRow extends StatelessWidget {
  final IconData icon;
  final Color iconBgColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const IosGroupedRow({
    super.key,
    required this.icon,
    required this.iconBgColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // One VoiceOver stop: "title, subtitle, switch, on" rather than an
    // unlabelled switch after the text.
    return MergeSemantics(child: Semantics(button: onTap != null ? true : null, child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconBgColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: iconBgColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    PIcons.chevron_right_rounded,
                    size: 18,
                    color: AppTheme.textMuted,
                  ),
            ],
          ),
        ),
      ),
    )));
  }
}

// ── Knowledgebase Tradition Lenses Catalog & Controls ─────────────────────────

const List<Map<String, dynamic>> kBuiltinTraditionLensesFallback = [
  {
    'id': 'astronomy',
    'label': 'Astronomy & Science',
    'symbol': '🔭',
    'description': 'NASA / JPL physical metrics & Laminar One telemetry.',
    'isBuiltin': true,
    'articleCount': 50,
    'factoidCount': 12,
  },
  {
    'id': 'hellenistic',
    'label': 'Hellenistic',
    'symbol': '🏛',
    'description': 'Sect (hairesis), lots, whole-sign houses, and aphesis.',
    'isBuiltin': true,
    'articleCount': 32,
    'factoidCount': 14,
  },
  {
    'id': 'medieval',
    'label': 'Medieval & Traditional',
    'symbol': '⚜',
    'description': 'Essential dignities, bounds, cazimi, and triplicity lords.',
    'isBuiltin': true,
    'articleCount': 24,
    'factoidCount': 8,
  },
  {
    'id': 'jewish',
    'label': 'Jewish & Kabbalistic',
    'symbol': '✡',
    'description': 'Mazal, Sefer Yetzirah, Ibn Ezra, Maimonides and the Kabbalists.',
    'isBuiltin': true,
    'articleCount': 1,
    'factoidCount': 12,
  },
  {
    'id': 'vedic',
    'label': 'Vedic / Jyotisha',
    'symbol': 'ॐ',
    'description': 'Sidereal ayanamsa, 27 nakshatras, graha names, drishti, tithi.',
    'isBuiltin': true,
    'articleCount': 28,
    'factoidCount': 12,
  },
  {
    'id': 'modern',
    'label': 'Modern',
    'symbol': '✦',
    'description': 'Outer-planet discovery eras (Uranus, Neptune, Pluto, Chiron).',
    'isBuiltin': true,
    'articleCount': 34,
    'factoidCount': 10,
  },
  {
    'id': 'uranian',
    'label': 'Uranian / Cosmobiology',
    'symbol': '⌖',
    'description': '90° and 45° dial harmonics, midpoints, and planetary pictures.',
    'isBuiltin': true,
    'articleCount': 18,
    'factoidCount': 6,
  },
  {
    'id': 'mundane',
    'label': 'Mundane & Cycles',
    'symbol': '🌐',
    'description': 'Secular synodic cycles, eclipses, and deep-time conjunctions.',
    'isBuiltin': true,
    'articleCount': 14,
    'factoidCount': 6,
  },
  {
    'id': 'personal',
    'label': 'My Notes',
    'symbol': '✎',
    'description': 'User-contributed Knowledgebase articles and field notes.',
    'isBuiltin': true,
    'articleCount': 0,
    'factoidCount': 0,
  },
];

List<Map<String, dynamic>> resolveTraditionLensCatalog({
  List<String> extraCustomIds = const [],
}) {
  List<Map<String, dynamic>> items = [];
  if (ParabolaBridge.isAvailable) {
    try {
      final raw = ParabolaBridge().listTraditionLenses();
      final list = (raw?['lenses'] as List?)
          ?.whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (list != null && list.isNotEmpty) {
        items = list;
      }
    } catch (_) {}
  }
  if (items.isEmpty) {
    items = kBuiltinTraditionLensesFallback
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  final seen = items.map((e) => (e['id'] as String?)?.toLowerCase() ?? '').toSet();
  for (final raw in extraCustomIds) {
    final clean = raw.trim().toLowerCase();
    if (clean.isEmpty || !seen.add(clean)) continue;
    items.add({
      'id': clean,
      'label': clean[0].toUpperCase() + clean.substring(1),
      'symbol': '◈',
      'description': 'Custom user tradition lens.',
      'isBuiltin': false,
      'articleCount': 1,
      'factoidCount': 0,
    });
  }
  return items;
}

Color colorForTraditionLens(String id) {
  switch (id.trim().toLowerCase()) {
    case 'astronomy':
      return AppTheme.secondary;
    case 'hellenistic':
      return AppTheme.gold;
    case 'medieval':
      return AppTheme.warning;
    case 'vedic':
      return AppTheme.success;
    case 'modern':
      return AppTheme.primary;
    case 'uranian':
      return AppTheme.palette.aspectQuincunx;
    case 'mundane':
      return AppTheme.error;
    case 'personal':
      return AppTheme.gold;
    default:
      return AppTheme.secondary;
  }
}

String labelForTraditionLens(String id) {
  final clean = id.trim().toLowerCase();
  for (final item in kBuiltinTraditionLensesFallback) {
    if (item['id'] == clean) return item['label'] as String;
  }
  if (clean.isEmpty) return 'General';
  return clean[0].toUpperCase() + clean.substring(1);
}

class TraditionLensChipBar extends StatelessWidget {
  final List<Map<String, dynamic>>? lenses;
  final VoidCallback? onOpenSheet;

  const TraditionLensChipBar({
    super.key,
    this.lenses,
    this.onOpenSheet,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final cfg = AppThemeController.instance.knowledgeLenses;
        final l10n = l10nOf(context);
        final lang = AppThemeController.instance.activeLanguageCode;
        final items = [
          for (final l in lenses ?? resolveTraditionLensCatalog())
            KbLocalizer.localizeLens(l, lang),
        ];
        final allIds = items.map((e) => (e['id'] as String?) ?? '').toList();

        return SingleChildScrollView(
          key: const Key('kb_lenses_bar'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  key: const Key('kb_lens_all'),
                  selected: cfg.showAllLenses,
                  avatar: const Text('✦', style: TextStyle(fontSize: 12)),
                  label: Text(l10n.shellAllLenses, style: const TextStyle(fontSize: 11)),
                  visualDensity: AppDensity.compact,
                  onSelected: (selected) {
                    if (selected) {
                      AppThemeController.instance
                          .enableAllKnowledgeLenses(knownAllLensIds: allIds);
                    } else {
                      AppThemeController.instance.setKnowledgeLenses(
                        showAllLenses: false,
                        enabledLenses: const ['astronomy', 'personal'],
                      );
                    }
                  },
                ),
              ),
              for (final lens in items)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _buildLensChip(lens, cfg, allIds),
                ),
              if (onOpenSheet != null)
                ActionChip(
                  avatar: Icon(PIcons.tune_rounded,
                      size: 14, color: AppTheme.secondary),
                  label: Text(l10n.shellCustomize, style: const TextStyle(fontSize: 11)),
                  visualDensity: AppDensity.compact,
                  onPressed: onOpenSheet,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLensChip(
    Map<String, dynamic> lens,
    KnowledgeLensConfig cfg,
    List<String> allIds,
  ) {
    final id = (lens['id'] as String?) ?? '';
    final sym = (lens['symbol'] as String?) ?? '◈';
    final label = (lens['label'] as String?) ?? id;
    final active = cfg.isLensActive(id);
    final accent = colorForTraditionLens(id);

    return FilterChip(
      key: Key('kb_lens_$id'),
      selected: active,
      selectedColor: accent.withValues(alpha: 0.22),
      checkmarkColor: accent,
      side: BorderSide(
        color: active ? accent.withValues(alpha: 0.65) : AppTheme.border,
      ),
      avatar: Text(sym, style: const TextStyle(fontSize: 12)),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? AppTheme.text : AppTheme.textMuted,
        ),
      ),
      visualDensity: AppDensity.compact,
      onSelected: (_) => AppThemeController.instance
          .toggleKnowledgeLens(id, knownAllLensIds: allIds),
    );
  }
}

Future<void> _showIosDraggableSheet({
  required BuildContext context,
  required Key sheetKey,
  required double minChildSize,
  required IconData icon,
  required String title,
  Widget? Function(BuildContext ctx, AppThemeController ctrl)? trailingBuilder,
  required List<Widget> Function(BuildContext ctx, AppThemeController ctrl)
      childrenBuilder,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (ctx, _) {
        final ctrl = AppThemeController.instance;
        final trailing = trailingBuilder?.call(ctx, ctrl);
        return DraggableScrollableSheet(
          key: sheetKey,
          expand: false,
          initialChildSize: 0.72,
          minChildSize: minChildSize,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(icon, color: AppTheme.secondary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              ...childrenBuilder(ctx, ctrl),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> showTraditionLensesSheet(BuildContext context) {
  final initL10n = l10nOf(context);
  return _showIosDraggableSheet(
      context: context,
      sheetKey: const Key('tradition_lenses_sheet'),
      minChildSize: 0.45,
      icon: PIcons.filter_alt_rounded,
      title: initL10n.kbTraditionLensesTitle,
      trailingBuilder: (tCtx, ctrl) {
        final l10n = l10nOf(tCtx);
        final allIds = resolveTraditionLensCatalog()
            .map((e) => (e['id'] as String?) ?? '')
            .toList();
        return TextButton(
          key: const Key('lenses_enable_all_btn'),
          onPressed: () => ctrl.enableAllKnowledgeLenses(
            knownAllLensIds: allIds,
          ),
          child: Text(l10n.actionShowAll),
        );
      },
      childrenBuilder: (ctx, ctrl) {
        final l10n = l10nOf(ctx);
        final lang = ctrl.activeLanguageCode;
        final cfg = ctrl.knowledgeLenses;
        final rawLenses = resolveTraditionLensCatalog();
        final lenses = [
          for (final l in rawLenses) KbLocalizer.localizeLens(l, lang),
        ];
        final allIds = lenses.map((e) => (e['id'] as String?) ?? '').toList();
        return [
              Text(
                l10n.kbTraditionLensesSubtitle,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                key: const Key('lenses_show_all_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  l10n.kbActivateAllLensesTitle,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  l10n.kbActivateAllLensesSubtitle,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                ),
                value: cfg.showAllLenses,
                onChanged: (val) {
                  if (val) {
                    AppThemeController.instance
                        .enableAllKnowledgeLenses(knownAllLensIds: allIds);
                  } else {
                    AppThemeController.instance.setKnowledgeLenses(
                      showAllLenses: false,
                      enabledLenses: const ['astronomy', 'personal'],
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: Text(l10n.shellLensAstronomyOnly,
                        style: const TextStyle(fontSize: 11)),
                    onPressed: () =>
                        AppThemeController.instance.setKnowledgeLenses(
                      showAllLenses: false,
                      enabledLenses: const ['astronomy', 'personal'],
                    ),
                  ),
                  ActionChip(
                    label: Text(l10n.shellLensHellenistic,
                        style: const TextStyle(fontSize: 11)),
                    onPressed: () =>
                        AppThemeController.instance.setKnowledgeLenses(
                      showAllLenses: false,
                      enabledLenses: const [
                        'astronomy',
                        'hellenistic',
                        'medieval',
                        'personal',
                      ],
                    ),
                  ),
                  ActionChip(
                    label: Text(l10n.shellLensVedic,
                        style: const TextStyle(fontSize: 11)),
                    onPressed: () =>
                        AppThemeController.instance.setKnowledgeLenses(
                      showAllLenses: false,
                      enabledLenses: const ['astronomy', 'vedic', 'personal'],
                    ),
                  ),
                  ActionChip(
                    label: Text(l10n.shellLensModern,
                        style: const TextStyle(fontSize: 11)),
                    onPressed: () =>
                        AppThemeController.instance.setKnowledgeLenses(
                      showAllLenses: false,
                      enabledLenses: const [
                        'astronomy',
                        'modern',
                        'uranian',
                        'mundane',
                        'personal',
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final (adjacent, group) in [
                (false, lenses.where((l) => l['kind'] != 'adjacent').toList()),
                (true, lenses.where((l) => l['kind'] == 'adjacent').toList()),
              ])
                if (group.isNotEmpty || adjacent) ...[
                  if (adjacent) const SizedBox(height: 14),
                  IosGroupedCard(
                    key: Key('lenses_group_${adjacent ? 'adjacent' : 'tradition'}'),
                    header: adjacent ? l10n.shellAdjacentSystems : l10n.kbIndividualLensesHeader,
                    children: [
                      for (final l in group)
                    Builder(
                      builder: (_) {
                        final id = (l['id'] as String?) ?? '';
                        final label = (l['label'] as String?) ?? id;
                        final desc = (l['description'] as String?) ?? '';
                        final sym = (l['symbol'] as String?) ?? '◈';
                        final artCount = (l['articleCount'] as num?)?.toInt() ?? 0;
                        final facCount = (l['factoidCount'] as num?)?.toInt() ?? 0;
                        final active = cfg.isLensActive(id);
                        return SwitchListTile.adaptive(
                          key: Key('lenses_sheet_toggle_$id'),
                          secondary: Text(sym, style: const TextStyle(fontSize: 18)),
                          title: Text(
                            label,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            l10n.shellLensCounts(desc, artCount, facCount),
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                            ),
                          ),
                          value: active,
                          onChanged: (_) => AppThemeController.instance
                              .toggleKnowledgeLens(id, knownAllLensIds: allIds),
                        );
                      },
                    ),
                      if (adjacent)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            l10n.shellAdjacentSystemsNote,
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
            ];
          },
    );
}

// ── Chart Wallpaper & Frosted Glass Picker Sheet ─────────────────────────────

Future<void> showChartWallpaperSheet(BuildContext context) =>
    _showIosDraggableSheet(
      context: context,
      sheetKey: const Key('chart_wallpaper_sheet'),
      minChildSize: 0.48,
      icon: PIcons.wallpaper_rounded,
      title: l10nOf(context).shellWallpaperSheetTitle,
      trailingBuilder: (_, ctrl) {
        final app = ctrl.chartAppearance;
        if (!app.hasWallpaper) return null;
        return TextButton(
          onPressed: () => ctrl.updateChartAppearance(
            app.copyWith(
              wallpaperKind: 'none',
              wallpaperPresetId: 'none',
              clearCustomWallpaper: true,
              wheelFrostedGlass: false,
            ),
          ),
          child: Text(l10nOf(context).shellReset),
        );
      },
      childrenBuilder: (ctx, ctrl) {
        final app = ctrl.chartAppearance;
        final l10n = l10nOf(ctx);
        Future<void> pickCustomPhoto() async {
          String? pickedPath;
          String? pickedName;
          final files = await ParabolaPlatformService.instance.pickMediaFiles(
            allowMultiple: false,
            mimeTypes: const ['image/*'],
          );
          if (files.isNotEmpty) {
            pickedPath = files.first.path;
            pickedName = files.first.name;
          } else if (ctx.mounted) {
            pickedPath = await showDialog<String>(
              context: ctx,
              builder: (_) => const _ManualWallpaperPathDialog(),
            );
          }
          if (pickedPath != null && pickedPath.trim().isNotEmpty) {
            ctrl.importChartWallpaper(pickedPath.trim(), label: pickedName);
          }
        }
        return [
              const SizedBox(height: 4),
              Text(
                l10n.shellWallpaperIntro,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.shellWallpaperPresets,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: kChartWallpaperPresets.map((p) {
                  final selected = (p.id == 'none' && !app.hasWallpaper) ||
                      (app.wallpaperKind == 'preset' &&
                          app.wallpaperPresetId == p.id);
                  return InkWell(
                    key: Key('wallpaper_preset_${p.id}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => ctrl.updateChartAppearance(
                      app.copyWith(
                        wallpaperKind: p.id == 'none' ? 'none' : 'preset',
                        wallpaperPresetId: p.id,
                      ),
                    ),
                    child: Container(
                      width: 96,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceHighlight,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? AppTheme.primary : AppTheme.border,
                          width: selected ? 2.0 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 82,
                              height: 52,
                              child: (p.assetPath != null)
                                  ? Image.asset(
                                      p.assetPath!,
                                      fit: BoxFit.cover,
                                      // Fourteen 4K wallpapers at once would take 450 MB.
                                      cacheWidth: 360,
                                      errorBuilder: (_, _, _) => DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: p.gradientColors,
                                          ),
                                        ),
                                      ),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: p.gradientColors,
                                        ),
                                      ),
                                      child: p.id == 'none'
                                          ? Icon(PIcons.layers_clear_rounded,
                                              size: 20, color: AppTheme.textMuted)
                                          : null,
                                    ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            p.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? AppTheme.secondary : AppTheme.text,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (app.customWallpapers.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  l10n.shellYourWallpapers,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: app.customWallpapers.map((w) {
                    final selected = app.wallpaperKind == 'custom_file' &&
                        app.customWallpaperPath == w.path;
                    final name = (w.label?.trim().isNotEmpty ?? false)
                        ? w.label!
                        : w.path.split('/').last;
                    final file = resolveWallpaperFile(w.path);
                    final thumbFallback = Center(
                      child: Icon(
                        PIcons.image_not_supported_rounded,
                        size: 20,
                        color: AppTheme.textMuted,
                      ),
                    );
                    return InkWell(
                      key: Key('custom_wallpaper_${w.id}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => ctrl.selectCustomWallpaper(w.path),
                      child: Container(
                        width: 96,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceHighlight,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color:
                                selected ? AppTheme.primary : AppTheme.border,
                            width: selected ? 2.0 : 1.0,
                          ),
                        ),
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 82,
                                    height: 52,
                                    child: file != null
                                        ? Image.file(
                                            file,
                                            fit: BoxFit.cover,
                                            cacheWidth: 360,
                                            errorBuilder: (_, _, _) =>
                                                thumbFallback,
                                          )
                                        : thumbFallback,
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    key: Key('custom_wallpaper_remove_${w.id}'),
                                    onTap: () async {
                                      final ok = await confirmDestructiveAction(
                                        ctx,
                                        title: l10n.shellRemoveWallpaperTitle,
                                        message: l10n.shellRemoveWallpaperMessage(name),
                                        confirmLabel: l10n.shellRemove,
                                        isPermanent: true,
                                      );
                                      if (ok) ctrl.removeChartWallpaper(w.id);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: const BoxDecoration(
                                        color: Colors.black54,
                                        shape: BoxShape.circle,
                                      ),
                                      // White over the dark scrim reads on every theme.
                                      child: const Icon(
                                        PIcons.close_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color:
                                    selected ? AppTheme.secondary : AppTheme.text,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('wallpaper_pick_custom_btn'),
                onPressed: pickCustomPhoto,
                icon: const Icon(PIcons.add_photo_alternate_rounded, size: 18),
                label: Text(l10n.shellAddWallpaper),
              ),
              const SizedBox(height: 14),
              IosGroupedCard(
                header: l10n.shellFrostedGlassHeader,
                children: [
                  SwitchListTile.adaptive(
                    key: const Key('wallpaper_frosted_switch'),
                    title: Text(
                      l10n.shellFrostedGlassBlur,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      l10n.shellFrostedGlassBlurSub,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    value: app.wheelFrostedGlass,
                    onChanged: (v) => ctrl.updateChartAppearance(
                      app.copyWith(wheelFrostedGlass: v),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sliderRow(
                          l10n.shellGlassBlurRadius,
                          '${app.wheelBlurSigma.toStringAsFixed(0)} px',
                          app.wheelBlurSigma,
                          0.0,
                          24.0,
                          (v) => ctrl.updateChartAppearance(
                            app.copyWith(wheelBlurSigma: v),
                          ),
                        ),
                        _sliderRow(
                          l10n.shellWheelSurfaceTint,
                          '${(app.wheelGlassOpacity * 100).round()}%',
                          app.wheelGlassOpacity,
                          0.0,
                          0.96,
                          (v) => ctrl.updateChartAppearance(
                            app.copyWith(wheelGlassOpacity: v),
                          ),
                        ),
                        _sliderRow(
                          l10n.shellWallpaperDimming,
                          '${(app.wallpaperDim * 100).round()}%',
                          app.wallpaperDim,
                          0.0,
                          0.85,
                          (v) => ctrl.updateChartAppearance(
                            app.copyWith(wallpaperDim: v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ];
          },
    );

// ── Planet Glyphs, Colors & Dynamic Sun/Moon Sheet ───────────────────────────

const List<({String body, String glyph})> _kGlyphBodies = [
  (body: 'Sun', glyph: '☉'),
  (body: 'Moon', glyph: '☽'),
  (body: 'Mercury', glyph: '☿'),
  (body: 'Venus', glyph: '♀'),
  (body: 'Mars', glyph: '♂'),
  (body: 'Jupiter', glyph: '♃'),
  (body: 'Saturn', glyph: '♄'),
  (body: 'Uranus', glyph: '♅'),
  (body: 'Neptune', glyph: '♆'),
  (body: 'Pluto', glyph: '♇'),
  (body: 'Chiron', glyph: '⚷'),
  (body: 'Mean Node', glyph: '☊'),
  (body: 'South Node', glyph: '☋'),
];

const List<Color> _kGlyphSwatches = [
  Color(0xFFFFFFFF),
  Color(0xFFF2F2F7),
  Color(0xFFA1A1AA),
  Color(0xFF5C5C62),
  Color(0xFF1D1D1F),
  Color(0xFF0A84FF),
  Color(0xFF64D2FF),
  Color(0xFF5E5CE6),
  Color(0xFFBF5AF2),
  Color(0xFFCC79A7),
  Color(0xFFFF375F),
  Color(0xFFFF453A),
  Color(0xFFFF9F0A),
  Color(0xFFFFD60A),
  Color(0xFFF0E442),
  Color(0xFF30D158),
  Color(0xFF56B4E9),
  Color(0xFFE69F00),
  Color(0xFFD55E00),
  Color(0xFF00C7BE),
];

class _GlyphColorChoice {
  final Color? color;
  const _GlyphColorChoice(this.color);
}

Widget _glyphPackRow(
  BuildContext ctx,
  AppThemeController ctrl,
  String title,
  String subtitle,
  GlyphPack pack,
  Key key,
) {
  final selected = ctrl.chartAppearance.glyphs.pack == pack;
  return IosGroupedRow(
    key: key,
    icon: switch (pack) {
      GlyphPack.classic => PIcons.text_fields_rounded,
      GlyphPack.emoji => PIcons.emoji_emotions_rounded,
      GlyphPack.emojiPaired => PIcons.palette_rounded,
    },
    iconBgColor: pack == GlyphPack.classic
        ? AppTheme.secondary
        : const Color(0xFFFF9F0A),
    title: title,
    subtitle: subtitle,
    trailing: Icon(
      selected ? PIcons.check_circle_rounded : PIcons.circle_outlined,
      size: 19,
      color: selected ? AppTheme.secondary : AppTheme.textMuted,
    ),
    onTap: selected ? null : () => ctrl.setGlyphPack(pack),
  );
}

Future<void> showChartGlyphSheet(BuildContext context) =>
    _showIosDraggableSheet(
      context: context,
      sheetKey: const Key('chart_glyph_sheet'),
      minChildSize: 0.55,
      icon: PIcons.palette_rounded,
      title: l10nOf(context).shellGlyphSheetTitle,
      trailingBuilder: (_, ctrl) {
        final before = ctrl.chartAppearance.glyphs;
        if (before.overrides.isEmpty) return null;
        return TextButton(
          key: const Key('glyph_reset_all_btn'),
          onPressed: () {
            ctrl.resetGlyphOverrides();
            showUndoToast(context, l10nOf(context).shellResetDone,
                () => ctrl.setGlyphStyle(before));
          },
          child: Text(l10nOf(context).shellResetAll),
        );
      },
      childrenBuilder: (ctx, ctrl) {
        final style = ctrl.chartAppearance.glyphs;
        final l10n = l10nOf(ctx);
        return [
          Text(
            l10n.shellGlyphIntro,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          IosGroupedCard(
            header: l10n.shellGlyphPackHeader,
            children: [
              _glyphPackRow(
                ctx,
                ctrl,
                l10n.shellGlyphClassic,
                l10n.shellGlyphClassicSub,
                GlyphPack.classic,
                const Key('glyph_pack_classic_btn'),
              ),
              _glyphPackRow(
                ctx,
                ctrl,
                l10n.shellGlyphEmojiPack,
                l10n.shellGlyphEmojiPackSub,
                GlyphPack.emoji,
                const Key('glyph_pack_emoji_btn'),
              ),
              _glyphPackRow(
                ctx,
                ctrl,
                l10n.shellGlyphEmojiPaired,
                l10n.shellGlyphEmojiPairedSub,
                GlyphPack.emojiPaired,
                const Key('glyph_pack_emoji_paired_btn'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          IosGroupedCard(
            header: l10n.shellDynamicSunMoonHeader,
            children: [
              SwitchListTile.adaptive(
                key: const Key('glyph_dynamic_sun_moon_switch'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: Text(
                  l10n.shellDynamicSunMoon,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  l10n.shellDynamicSunMoonSub,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                ),
                value: style.dynamicSunMoon,
                onChanged: (v) => ctrl.setDynamicSunMoon(v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          IosGroupedCard(
            header: l10n.shellBodyGlyphsHeader,
            children: [
              for (final entry in _kGlyphBodies)
                _glyphBodyRow(ctx, ctrl, entry.body, entry.glyph),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            l10n.shellIcons8Credit,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 10.5,
              height: 1.4,
            ),
          ),
        ];
      },
    );

Widget _glyphBodyRow(
  BuildContext ctx,
  AppThemeController ctrl,
  String body,
  String fallbackGlyph,
) {
  final key = body.toLowerCase().replaceAll(' ', '_');
  final style = ctrl.chartAppearance.glyphs;
  final override = style.overrideFor(body);
  final pairedEmoji =
      style.pack == GlyphPack.emojiPaired ? emojiPackGlyph(body) : null;
  final previewColor = override?.colorValue ??
      (pairedEmoji != null
          ? readableTint(kEmojiGlyphColors[pairedEmoji] ?? AppTheme.text,
              AppTheme.surface)
          : AppTheme.text);
  final asset = override?.asset;
  final file = asset == null ? null : resolveWallpaperFile(asset);
  final packGlyph =
      style.pack == GlyphPack.emoji
          ? (emojiPackGlyph(body) ?? fallbackGlyph)
          : fallbackGlyph;
  final l10n = l10nOf(ctx);
  final subtitleParts = <String>[];
  if (override?.text != null) subtitleParts.add(l10n.shellGlyphSymbolValue(override!.text!));
  if (asset != null) subtitleParts.add(l10n.shellGlyphCustomArtwork);
  if (override?.color != null) subtitleParts.add(l10n.shellGlyphCustomColour);

  Widget preview() {
    if (file != null) {
      final lower = file.path.toLowerCase();
      if (lower.endsWith('.svg')) {
        return SvgPicture(
          SvgFileLoader(file),
          width: 26,
          height: 26,
          colorFilter: ColorFilter.mode(previewColor, BlendMode.srcIn),
        );
      }
      return Image.file(
        file,
        width: 26,
        height: 26,
        color: previewColor,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder: (_, _, _) => Text(
          fallbackGlyph,
          style: TextStyle(color: previewColor, fontSize: 20),
        ),
      );
    }
    final text = override?.text ?? packGlyph;
    if (override?.text == null && style.pack == GlyphPack.emoji && emojiPackGlyph(body) != null) {
      return SvgPicture.asset(
        twemojiAsset(packGlyph),
        width: 24,
        height: 24,
        errorBuilder: (_, _, _) => Text(text, style: const TextStyle(fontSize: 20)),
      );
    }
    return Text(
      text,
      style: TextStyle(
        color: previewColor,
        fontSize: text.runes.length <= 2 ? 20 : 13,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  return Padding(
    key: Key('glyph_row_$key'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    child: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: AppTheme.border.withValues(alpha: 0.7)),
          ),
          alignment: Alignment.center,
          child: preview(),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localizeAstroName(l10n, body),
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitleParts.isEmpty
                    ? switch (style.pack) {
                        GlyphPack.classic => l10n.shellGlyphClassicOne,
                        GlyphPack.emoji => l10n.shellGlyphEmojiOne,
                        GlyphPack.emojiPaired => l10n.shellGlyphPairedOne,
                      }
                    : subtitleParts.join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
              ),
            ],
          ),
        ),
        _glyphIconButton(
          key: Key('glyph_color_btn_$key'),
          icon: PIcons.palette_outlined,
          tooltip: l10n.shellGlyphCustomColour,
          onPressed: () async {
            final choice = await _showGlyphColorDialog(ctx, previewColor);
            if (choice != null) ctrl.setGlyphColor(body, choice.color);
          },
        ),
        _glyphIconButton(
          key: Key('glyph_text_btn_$key'),
          icon: PIcons.text_fields_rounded,
          tooltip: l10n.shellGlyphTypeSymbol,
          onPressed: () async {
            final text = await _showGlyphTextDialog(ctx, override?.text);
            if (text != null) ctrl.setGlyphText(body, text);
          },
        ),
        _glyphIconButton(
          key: Key('glyph_image_btn_$key'),
          icon: PIcons.add_photo_alternate_outlined,
          tooltip: l10n.shellGlyphImport,
          onPressed: () => _pickGlyphArtwork(ctx, ctrl, body),
        ),
        _glyphIconButton(
          key: Key('glyph_clear_btn_$key'),
          icon: PIcons.undo_rounded,
          tooltip: l10n.shellGlyphResetBody,
          onPressed: override == null ? null : () => ctrl.clearGlyphOverride(body),
        ),
      ],
    ),
  );
}

Widget _glyphIconButton({
  required Key key,
  required IconData icon,
  required String tooltip,
  required VoidCallback? onPressed,
}) {
  return IconButton(
    key: key,
    icon: Icon(icon, size: 17),
    color: AppTheme.secondary,
    tooltip: tooltip,
    visualDensity: AppDensity.compact,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    padding: EdgeInsets.zero,
    onPressed: onPressed,
  );
}

Future<_GlyphColorChoice?> _showGlyphColorDialog(
  BuildContext context,
  Color current,
) {
  return showDialog<_GlyphColorChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10nOf(ctx).shellGlyphColourTitle),
      content: SizedBox(
        width: 300,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final color in _kGlyphSwatches)
                    InkWell(
                      key: Key(
                        'glyph_color_swatch_${glyphColorToHex(color).substring(1)}',
                      ),
                      onTap: () =>
                          Navigator.pop(ctx, _GlyphColorChoice(color)),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: color.toARGB32() == current.toARGB32()
                                ? AppTheme.secondary
                                : AppTheme.border,
                            width: color.toARGB32() == current.toARGB32()
                                ? 2.0
                                : 1.0,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                key: const Key('glyph_color_theme_btn'),
                onPressed: () =>
                    Navigator.pop(ctx, const _GlyphColorChoice(null)),
                icon: const Icon(PIcons.format_color_reset_rounded, size: 17),
                label: Text(l10nOf(ctx).shellUseThemeColour),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10nOf(ctx).actionCancel),
        ),
      ],
    ),
  );
}

Future<String?> _showGlyphTextDialog(BuildContext context, String? current) {
  final controller = TextEditingController(text: current ?? '');
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10nOf(ctx).shellGlyphSymbolTitle),
      content: TextField(
        key: const Key('glyph_text_field'),
        controller: controller,
        autofocus: true,
        maxLength: 8,
        decoration: InputDecoration(
          labelText: l10nOf(ctx).shellGlyphSymbolLabel,
          hintText: 'e.g. ☉  🌞  SUN',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10nOf(ctx).actionCancel),
        ),
        TextButton(
          key: const Key('glyph_text_clear_btn'),
          onPressed: () => Navigator.pop(ctx, ''),
          child: Text(l10nOf(ctx).actionClear),
        ),
        ElevatedButton(
          key: const Key('glyph_text_apply_btn'),
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: Text(l10nOf(ctx).shellApply),
        ),
      ],
    ),
  );
}

Future<void> _pickGlyphArtwork(
  BuildContext ctx,
  AppThemeController ctrl,
  String body,
) async {
  String? path;
  try {
    final files = await ParabolaPlatformService.instance.pickMediaFiles(
      allowMultiple: false,
      mimeTypes: const [
        'image/png',
        'image/jpeg',
        'image/webp',
        'image/svg+xml',
        'image/*',
      ],
    );
    if (files.isNotEmpty) path = files.first.path;
  } catch (_) {}
  if (path == null && ctx.mounted) {
    path = await showDialog<String>(
      context: ctx,
      builder: (_) => const _ManualGlyphPathDialog(),
    );
  }
  if (path == null || path.trim().isEmpty) return;
  ctrl.importGlyphImage(path, body, label: body);
}

class _ManualGlyphPathDialog extends StatefulWidget {
  const _ManualGlyphPathDialog();

  @override
  State<_ManualGlyphPathDialog> createState() => _ManualGlyphPathDialogState();
}

class _ManualGlyphPathDialogState extends State<_ManualGlyphPathDialog> {
  final TextEditingController _pathCtrl = TextEditingController();

  @override
  void dispose() {
    _pathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10nOf(context).shellGlyphArtworkPathTitle),
      content: TextField(
        key: const Key('glyph_manual_path_field'),
        controller: _pathCtrl,
        decoration: InputDecoration(
          labelText: l10nOf(context).shellGlyphArtworkPathLabel,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10nOf(context).actionCancel),
        ),
        ElevatedButton(
          key: const Key('glyph_manual_path_apply_btn'),
          onPressed: () => Navigator.pop(context, _pathCtrl.text.trim()),
          child: Text(l10nOf(context).shellUseArtwork),
        ),
      ],
    );
  }
}

Widget _sliderRow(
  String label,
  String valueLabel,
  double value,
  double min,
  double max,
  ValueChanged<double> onChanged,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            valueLabel,
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      Slider.adaptive(
        value: value.clamp(min, max),
        min: min,
        max: max,
        onChanged: onChanged,
      ),
    ],
  );
}

class _ManualWallpaperPathDialog extends StatefulWidget {
  const _ManualWallpaperPathDialog();

  @override
  State<_ManualWallpaperPathDialog> createState() =>
      _ManualWallpaperPathDialogState();
}

class _ManualWallpaperPathDialogState extends State<_ManualWallpaperPathDialog> {
  final TextEditingController _pathCtrl = TextEditingController();

  @override
  void dispose() {
    _pathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10nOf(context).shellWallpaperPathTitle),
      content: TextField(
        key: const Key('wallpaper_manual_path_field'),
        controller: _pathCtrl,
        decoration: InputDecoration(
          labelText: l10nOf(context).shellWallpaperPathLabel,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10nOf(context).actionCancel),
        ),
        ElevatedButton(
          key: const Key('wallpaper_manual_path_apply_btn'),
          onPressed: () => Navigator.pop(context, _pathCtrl.text.trim()),
          child: Text(l10nOf(context).shellUsePhoto),
        ),
      ],
    );
  }
}

Future<bool> confirmDestructiveAction(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool isPermanent = false,
  String? secondaryDetail,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPermanent
                ? PIcons.warning_amber_rounded
                : PIcons.delete_outline_rounded,
            color: AppTheme.error,
            size: 22,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          if (secondaryDetail != null && secondaryDetail.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTheme.error.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                secondaryDetail,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel ?? l10nOf(ctx).actionCancel),
        ),
        CupertinoDialogAction(
          key: const Key('confirm_destructive_action_btn'),
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel ?? l10nOf(ctx).shellMoveToRecoveryBin),
        ),
      ],
    ),
  );
  return res == true;
}
