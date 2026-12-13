import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Size-aware preview and interactive widget card supporting all 6 OS widget families:
/// `lock_inline`, `lock_circular`, `lock_rect`, `small`, `medium`, and `large`.
class AstroWidgetCard extends StatelessWidget {
  final Map<String, dynamic> snapshot;
  final String? sizeOverride;
  final VoidCallback? onTap;
  final ValueChanged<String>? onOpenKbSlug;
  final Widget? trailingAction;

  /// A [kChartWallpaperPresets] id drawn behind the card; falls back to the
  /// snapshot's `wallpaperId`.
  final String? wallpaperId;

  const AstroWidgetCard({
    super.key,
    required this.snapshot,
    this.sizeOverride,
    this.onTap,
    this.onOpenKbSlug,
    this.trailingAction,
    this.wallpaperId,
  });

  static ChartWallpaperPreset? wallpaperFor(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in kChartWallpaperPresets) {
      if (p.id == id) return p;
    }
    return null;
  }

  static Color _parseHex(dynamic raw, Color fallback) {
    final s = (raw ?? '').toString().trim().replaceFirst('#', '');
    if (s.length == 6) {
      final v = int.tryParse('FF$s', radix: 16);
      if (v != null) return Color(v);
    } else if (s.length == 8) {
      final v = int.tryParse(s, radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  static Color _toneColor(String tone, Color accent, ColorScheme cs) {
    switch (tone) {
      case 'gold':
        return const Color(0xFFF3C66C);
      case 'good':
        return const Color(0xFF32D74B);
      case 'caution':
        return const Color(0xFFFF9F0A);
      case 'accent':
        return accent;
      default:
        return cs.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizeFamily = (sizeOverride ?? snapshot['size'] ?? 'medium')
        .toString()
        .toLowerCase();
    final title = (snapshot['title'] ?? 'PARABOLA').toString();
    final subtitle = (snapshot['subtitle'] ?? '').toString();
    final headline = (snapshot['headline'] ?? '').toString();
    final secondary = (snapshot['secondaryLine'] ?? '').toString();
    final tertiary = (snapshot['tertiaryLine'] ?? '').toString();
    final statusBadge = (snapshot['statusBadge'] ?? 'Live').toString();
    final lockInline = (snapshot['lockInlineText'] ?? headline).toString();
    final lockCircLbl = (snapshot['lockCircularLabel'] ?? 'SKY').toString();
    final lockCircVal = (snapshot['lockCircularValue'] ?? 'Live').toString();
    final tradition = (snapshot['tradition'] ?? 'hybrid').toString();
    final progressRaw = snapshot['progressFraction'];
    final double? progress = progressRaw is num
        ? progressRaw.toDouble().clamp(0.0, 1.0)
        : null;
    final provenance =
        (snapshot['provenance'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final rows = ((snapshot['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    final accent = _parseHex(snapshot['accentHex'], AppTheme.gold);
    final bg = _parseHex(snapshot['surfaceHex'], AppTheme.surface);
    final wallpaper = wallpaperFor(
      wallpaperId ?? snapshot['wallpaperId']?.toString(),
    );
    // Over a photo the scrim is dark, so text is always light.
    final txt = wallpaper != null
        ? Colors.white
        : _parseHex(snapshot['textHex'], AppTheme.text);
    final muted = wallpaper != null
        ? Colors.white.withValues(alpha: 0.72)
        : _parseHex(snapshot['mutedHex'], AppTheme.textMuted);
    final isWarningStatus =
        snapshot['vaultLockedRedacted'] == true ||
        snapshot['requiresLocationHint'] == true;

    Widget cardBody;
    switch (sizeFamily) {
      case 'lock_inline':
        cardBody = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PIcons.auto_awesome_rounded, size: 15, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                lockInline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: txt,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
        break;
      case 'lock_circular':
        cardBody = Row(
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.14),
                border: Border.all(color: accent, width: 2.2),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    lockCircLbl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: muted,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  Text(
                    lockCircVal,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: txt,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    headline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: txt,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        break;
      case 'lock_rect':
      case 'small':
        cardBody = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(
              title,
              statusBadge,
              tradition,
              accent,
              muted,
              isWarningStatus,
              trailingAction,
            ),
            const SizedBox(height: 6),
            Text(
              headline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: txt,
                fontSize: sizeFamily == 'lock_rect' ? 14 : 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (secondary.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                secondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
            if (progress != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
            ],
          ],
        );
        break;
      default:
        final visibleRows = sizeFamily == 'large' ? rows.take(6) : rows.take(3);
        cardBody = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(
              title,
              statusBadge,
              tradition,
              accent,
              muted,
              isWarningStatus,
              trailingAction,
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 11.5),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              headline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: txt,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (secondary.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                secondary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (tertiary.isNotEmpty && sizeFamily == 'large') ...[
              const SizedBox(height: 2),
              Text(
                tertiary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 11.5),
              ),
            ],
            if (progress != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
            ],
            if (visibleRows.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: visibleRows.map((r) {
                  final tone = (r['tone'] ?? 'neutral').toString();
                  final kb = (r['kbSlug'] ?? '').toString();
                  final toneCol = _toneColor(
                    tone,
                    accent,
                    Theme.of(context).colorScheme,
                  );
                  return InkWell(
                    onTap: kb.isNotEmpty && onOpenKbSlug != null
                        ? () => onOpenKbSlug!(kb)
                        : null,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: bg.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${r['glyph'] ?? '★'} ${r['label'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: toneCol,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            (r['value'] ?? '').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: txt,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if ((r['detail'] ?? '').toString().isNotEmpty &&
                              sizeFamily == 'large')
                            Text(
                              r['detail'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: 10.5),
                            ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            if (provenance['zodiac'] != null) ...[
              const SizedBox(height: 8),
              Text(
                '${provenance['zodiac']} · ${provenance['houseSystem'] ?? 'W'} · ${provenance['sect'] ?? 'Live'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: muted.withValues(alpha: 0.85),
                  fontSize: 10.5,
                ),
              ),
            ],
          ],
        );
        break;
    }

    final radius = BorderRadius.circular(sizeFamily == 'lock_inline' ? 20 : 22);
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: sizeFamily == 'lock_inline' ? 14 : 16,
        vertical: sizeFamily == 'lock_inline' ? 10 : 14,
      ),
      child: cardBody,
    );

    final Widget surface;
    if (wallpaper != null) {
      surface = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: _WallpaperBackdrop(preset: wallpaper)),
          // Frosted glass: a light blur plus a scrim that darkens toward the text.
          Positioned.fill(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.18),
                      Colors.black.withValues(alpha: 0.52),
                    ],
                  ),
                ),
              ),
            ),
          ),
          content,
        ],
      );
    } else {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(bg, Colors.white, 0.05)!, bg],
          ),
        ),
        child: content,
      );
    }

    return Semantics(
      label: '$title widget: $headline. $secondary',
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  // Hairline glass rim, tinted by the widget's accent.
                  border: Border.all(
                    color: Color.lerp(
                      Colors.white,
                      accent,
                      0.35,
                    )!.withValues(alpha: wallpaper != null ? 0.30 : 0.14),
                    width: 0.8,
                  ),
                ),
                child: surface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    String title,
    String statusBadge,
    String tradition,
    Color accent,
    Color muted,
    bool isWarningStatus,
    Widget? trailingAction,
  ) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              // Narrow cards: the tradition chip shrinks before it overflows.
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tradition.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        // Loose flex: the badge keeps its width until space runs out, then ellipsizes.
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color:
                  (isWarningStatus
                          ? const Color(0xFFFF9F0A)
                          : const Color(0xFF32D74B))
                      .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              statusBadge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isWarningStatus
                    ? const Color(0xFFFF9F0A)
                    : const Color(0xFF32D74B),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (trailingAction != null) ...[
          const SizedBox(width: 4),
          trailingAction,
        ],
      ],
    );
  }
}

class _WallpaperBackdrop extends StatelessWidget {
  final ChartWallpaperPreset preset;
  const _WallpaperBackdrop({required this.preset});

  @override
  Widget build(BuildContext context) {
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: preset.gradientColors,
        ),
      ),
    );
    final asset = preset.assetPath;
    if (asset == null) return gradient;
    return Image.asset(
      asset,
      fit: BoxFit.cover,
      // Widgets are small; decode small so a grid of them stays cheap.
      cacheWidth: 720,
      errorBuilder: (_, _, _) => gradient,
    );
  }
}
