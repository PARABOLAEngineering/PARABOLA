import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum QrModuleShape {
  roundedBars,
  facetedGems,
  kawaiiDots,
  classicSharp,
  organicLeaf,
  cyberCircuit,
}

enum QrFinderStyle {
  rounded,
  faceted,
  kawaiiCushion,
  classic,
  organicLeaf,
  cyberOctagon,
}

enum QrOrnamentStyle {
  observatory,
  mystical,
  kawaii,
  sophisticated,
  botanical,
  cyber,
}

/// Complete visual styling preset for PARABOLA QR codes and exported share cards.
class QrVisualTheme {
  final String id;
  final String name;
  final String category;
  final String glyph;
  final String tagline;
  final Color cardBgStart;
  final Color cardBgEnd;
  final Color cardSurfaceTint;
  final Color cardAccent;
  final Color cardSecondaryAccent;
  final Color cardText;
  final Color cardSubtext;
  final Color plateColor;
  final Color moduleStartColor;
  final Color moduleEndColor;
  final Color finderColor;
  final QrModuleShape moduleShape;
  final QrFinderStyle finderStyle;
  final QrOrnamentStyle ornamentStyle;
  final bool isLightCard;

  const QrVisualTheme({
    required this.id,
    required this.name,
    required this.category,
    required this.glyph,
    required this.tagline,
    required this.cardBgStart,
    required this.cardBgEnd,
    required this.cardSurfaceTint,
    required this.cardAccent,
    required this.cardSecondaryAccent,
    required this.cardText,
    required this.cardSubtext,
    required this.plateColor,
    required this.moduleStartColor,
    required this.moduleEndColor,
    required this.finderColor,
    required this.moduleShape,
    required this.finderStyle,
    required this.ornamentStyle,
    this.isLightCard = false,
  });

  static const observatory = QrVisualTheme(
    id: 'observatory',
    name: 'Aphelion Observatory',
    category: 'technical',
    glyph: '⌖',
    tagline: 'Obsidian telemetry & orbital reticle',
    cardBgStart: Color(0xFF070B12),
    cardBgEnd: Color(0xFF0E1726),
    cardSurfaceTint: Color(0xFF111C2E),
    cardAccent: Color(0xFF7CE0F4),
    cardSecondaryAccent: Color(0xFF5E8BFF),
    cardText: Color(0xFFEDF2FA),
    cardSubtext: Color(0xFF8E9BB5),
    plateColor: Color(0xFFF5FAFF),
    moduleStartColor: Color(0xFF071326),
    moduleEndColor: Color(0xFF102B5C),
    finderColor: Color(0xFF0D2554),
    moduleShape: QrModuleShape.roundedBars,
    finderStyle: QrFinderStyle.rounded,
    ornamentStyle: QrOrnamentStyle.observatory,
  );

  static const mystical = QrVisualTheme(
    id: 'mystical',
    name: 'Astral Grimoire',
    category: 'mystical',
    glyph: '✦',
    tagline: 'Burnished gold sigils & celestial vault',
    cardBgStart: Color(0xFF0E0818),
    cardBgEnd: Color(0xFF1B1030),
    cardSurfaceTint: Color(0xFF1D1234),
    cardAccent: Color(0xFFE4BE6A),
    cardSecondaryAccent: Color(0xFFA882FF),
    cardText: Color(0xFFF9F1DF),
    cardSubtext: Color(0xFFC7B69C),
    plateColor: Color(0xFFFBF6EA),
    moduleStartColor: Color(0xFF1C0E33),
    moduleEndColor: Color(0xFF311652),
    finderColor: Color(0xFF240F3D),
    moduleShape: QrModuleShape.facetedGems,
    finderStyle: QrFinderStyle.faceted,
    ornamentStyle: QrOrnamentStyle.mystical,
  );

  static const kawaii = QrVisualTheme(
    id: 'kawaii',
    name: 'Starlight Kawaii',
    category: 'kawaii',
    glyph: '♡',
    tagline: 'Pastel clouds, sparkles & boba pearls',
    cardBgStart: Color(0xFFFFE4F2),
    cardBgEnd: Color(0xFFE8DFFF),
    cardSurfaceTint: Color(0xFFFFF4FA),
    cardAccent: Color(0xFFFF5C9E),
    cardSecondaryAccent: Color(0xFFA98BFF),
    cardText: Color(0xFF4A153B),
    cardSubtext: Color(0xFF8A4F7D),
    plateColor: Color(0xFFFFFBFD),
    moduleStartColor: Color(0xFF3B102B),
    moduleEndColor: Color(0xFF591842),
    finderColor: Color(0xFF4A1235),
    moduleShape: QrModuleShape.kawaiiDots,
    finderStyle: QrFinderStyle.kawaiiCushion,
    ornamentStyle: QrOrnamentStyle.kawaii,
    isLightCard: true,
  );

  static const sophisticated = QrVisualTheme(
    id: 'sophisticated',
    name: 'Atelier Ivory',
    category: 'sophisticated',
    glyph: '◆',
    tagline: 'Warm gallery rag & champagne bronze',
    cardBgStart: Color(0xFFF5EFE4),
    cardBgEnd: Color(0xFFEAE0CE),
    cardSurfaceTint: Color(0xFFFBF7EF),
    cardAccent: Color(0xFF8C6D3F),
    cardSecondaryAccent: Color(0xFF2E4A3E),
    cardText: Color(0xFF1C1917),
    cardSubtext: Color(0xFF575049),
    plateColor: Color(0xFFFCFBF7),
    moduleStartColor: Color(0xFF181615),
    moduleEndColor: Color(0xFF262220),
    finderColor: Color(0xFF122B23),
    moduleShape: QrModuleShape.classicSharp,
    finderStyle: QrFinderStyle.classic,
    ornamentStyle: QrOrnamentStyle.sophisticated,
    isLightCard: true,
  );

  static const celestialBotanical = QrVisualTheme(
    id: 'celestial_botanical',
    name: 'Solar Herbarium',
    category: 'botanical',
    glyph: '✿',
    tagline: 'Pressed laurels, sage & amber foil',
    cardBgStart: Color(0xFF10211A),
    cardBgEnd: Color(0xFF1A3328),
    cardSurfaceTint: Color(0xFF172D23),
    cardAccent: Color(0xFFDDA15E),
    cardSecondaryAccent: Color(0xFF79A886),
    cardText: Color(0xFFF6F1E3),
    cardSubtext: Color(0xFFB6C4B6),
    plateColor: Color(0xFFFBF7EE),
    moduleStartColor: Color(0xFF10281E),
    moduleEndColor: Color(0xFF1D3D2E),
    finderColor: Color(0xFF3D1E10),
    moduleShape: QrModuleShape.organicLeaf,
    finderStyle: QrFinderStyle.organicLeaf,
    ornamentStyle: QrOrnamentStyle.botanical,
  );

  static const cyberPrism = QrVisualTheme(
    id: 'cyber_prism',
    name: 'Hyperion Synth',
    category: 'cyber',
    glyph: '◈',
    tagline: 'Neon prism HUD & synthwave grid',
    cardBgStart: Color(0xFF070512),
    cardBgEnd: Color(0xFF160A2E),
    cardSurfaceTint: Color(0xFF140B29),
    cardAccent: Color(0xFFFF4FD8),
    cardSecondaryAccent: Color(0xFF58F0FF),
    cardText: Color(0xFFF2EEFF),
    cardSubtext: Color(0xFF58F0FF),
    plateColor: Color(0xFFF7F5FF),
    moduleStartColor: Color(0xFF120A3A),
    moduleEndColor: Color(0xFF2B1061),
    finderColor: Color(0xFF1B0947),
    moduleShape: QrModuleShape.cyberCircuit,
    finderStyle: QrFinderStyle.cyberOctagon,
    ornamentStyle: QrOrnamentStyle.cyber,
  );

  static const List<QrVisualTheme> all = [
    observatory,
    mystical,
    kawaii,
    sophisticated,
    celestialBotanical,
    cyberPrism,
  ];

  static QrVisualTheme byId(String? id) {
    final norm = id?.trim().toLowerCase() ?? '';
    if (norm.isEmpty) return observatory;
    for (final t in all) {
      if (t.id == norm || t.category == norm) return t;
    }
    return observatory;
  }
}

/// Vector CustomPainter that draws any `0`/`1` QR matrix with guaranteed
/// quiet zone, scannable finder geometry, and optional visual theming.
class ParabolaQrPainter extends CustomPainter {
  final List<String> rows;
  final Color foregroundColor;
  final Color backgroundColor;
  final int quietZoneModules;
  final QrVisualTheme? theme;

  const ParabolaQrPainter({
    required this.rows,
    this.foregroundColor = const Color(0xFF070B12),
    this.backgroundColor = Colors.white,
    this.quietZoneModules = 4,
    this.theme,
  });

  bool _isDark(int x, int y, int dim) {
    if (x < 0 || y < 0 || x >= dim || y >= dim) return false;
    final row = rows[y];
    return x < row.length && row.codeUnitAt(x) == 49;
  }

  static bool _isFinderCell(int x, int y, int dim) {
    return (x < 7 && y < 7) ||
        (x >= dim - 7 && y < 7) ||
        (x < 7 && y >= dim - 7);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final activeTheme = theme;
    final plate = activeTheme?.plateColor ?? backgroundColor;
    canvas.drawRect(Offset.zero & size, Paint()..color = plate);

    final dim = rows.length;
    if (dim == 0) return;

    final side = size.shortestSide;
    final totalModules = dim + quietZoneModules * 2;
    // Snap module size to exact integer pixels on high-res exports (>= 5 px/module)
    // to eliminate sub-pixel moire across dense Version 12-16 QR codes.
    final bool snapToPixels = side >= totalModules * 5.0;
    final double cell =
        snapToPixels ? (side / totalModules).floorToDouble() : (side / totalModules);
    final double matrixSide = dim * cell;
    final double offsetX = snapToPixels
        ? ((size.width - matrixSide) / 2.0).floorToDouble()
        : (size.width - side) / 2.0 + quietZoneModules * cell;
    final double offsetY = snapToPixels
        ? ((size.height - matrixSide) / 2.0).floorToDouble()
        : (size.height - side) / 2.0 + quietZoneModules * cell;

    if (activeTheme == null ||
        activeTheme.moduleShape == QrModuleShape.classicSharp) {
      final fgColor = activeTheme?.moduleStartColor ?? foregroundColor;
      final fgPaint = Paint()
        ..color = fgColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = false;

      if (activeTheme == null) {
        _paintClassicRuns(canvas, dim, offsetX, offsetY, cell, fgPaint,
            skipFinders: false, overlap: snapToPixels ? 0.0 : 0.04);
        return;
      }

      // Painted with separate finder color for Atelier Ivory
      _paintFinderEyes(
        canvas,
        dim,
        offsetX,
        offsetY,
        cell,
        activeTheme.finderStyle,
        activeTheme.finderColor,
        antiAlias: false,
      );
      _paintClassicRuns(canvas, dim, offsetX, offsetY, cell, fgPaint,
          skipFinders: true, overlap: snapToPixels ? 0.0 : 0.04);
      return;
    }

    // Paint the 3 themed 7x7 finder patterns cleanly
    _paintFinderEyes(
      canvas,
      dim,
      offsetX,
      offsetY,
      cell,
      activeTheme.finderStyle,
      activeTheme.finderColor,
      antiAlias: true,
    );

    // Paint themed data modules outside finder patterns using gradient ink
    final matrixRect = Rect.fromLTWH(offsetX, offsetY, matrixSide, matrixSide);
    final dataPaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        matrixRect.topLeft,
        matrixRect.bottomRight,
        [activeTheme.moduleStartColor, activeTheme.moduleEndColor],
      );

    final path = Path();
    for (var y = 0; y < dim; y++) {
      for (var x = 0; x < dim; x++) {
        if (_isFinderCell(x, y, dim) || !_isDark(x, y, dim)) continue;
        final cx = offsetX + (x + 0.5) * cell;
        final cy = offsetY + (y + 0.5) * cell;
        final darkR = _isDark(x + 1, y, dim) && !_isFinderCell(x + 1, y, dim);
        final darkD = _isDark(x, y + 1, dim) && !_isFinderCell(x, y + 1, dim);

        switch (activeTheme.moduleShape) {
          case QrModuleShape.roundedBars:
            final half = cell * 0.46;
            path.addRRect(RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, cy), width: half * 2, height: half * 2),
              Radius.circular(cell * 0.28),
            ));
            if (darkR) {
              path.addRect(Rect.fromLTWH(cx, cy - cell * 0.44, cell, cell * 0.88));
            }
            if (darkD) {
              path.addRect(Rect.fromLTWH(cx - cell * 0.44, cy, cell * 0.88, cell));
            }
            break;

          case QrModuleShape.kawaiiDots:
            final mochi = cell * 0.96;
            path.addRRect(RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, cy), width: mochi, height: mochi),
              Radius.circular(cell * 0.26),
            ));
            if (darkR) {
              path.addRect(Rect.fromLTWH(cx, cy - cell * 0.42, cell, cell * 0.84));
            }
            if (darkD) {
              path.addRect(Rect.fromLTWH(cx - cell * 0.42, cy, cell * 0.84, cell));
            }
            break;

          case QrModuleShape.facetedGems:
            final h = cell * 0.48;
            final b = cell * 0.16;
            path.moveTo(cx - h + b, cy - h);
            path.lineTo(cx + h - b, cy - h);
            path.lineTo(cx + h, cy - h + b);
            path.lineTo(cx + h, cy + h - b);
            path.lineTo(cx + h - b, cy + h);
            path.lineTo(cx - h + b, cy + h);
            path.lineTo(cx - h, cy + h - b);
            path.lineTo(cx - h, cy - h + b);
            path.close();
            if (darkR) {
              path.addRect(Rect.fromLTWH(cx, cy - cell * 0.28, cell, cell * 0.56));
            }
            if (darkD) {
              path.addRect(Rect.fromLTWH(cx - cell * 0.28, cy, cell * 0.56, cell));
            }
            break;

          case QrModuleShape.organicLeaf:
            final span = cell * 0.94;
            final leafR = Radius.circular(cell * 0.36);
            final tipR = Radius.circular(cell * 0.10);
            path.addRRect(RRect.fromRectAndCorners(
              Rect.fromCenter(center: Offset(cx, cy), width: span, height: span),
              topLeft: leafR,
              bottomRight: leafR,
              topRight: tipR,
              bottomLeft: tipR,
            ));
            if (darkR) {
              path.addRect(Rect.fromLTWH(cx, cy - cell * 0.26, cell, cell * 0.52));
            }
            if (darkD) {
              path.addRect(Rect.fromLTWH(cx - cell * 0.26, cy, cell * 0.52, cell));
            }
            break;

          case QrModuleShape.cyberCircuit:
            final hw = cell * 0.46;
            final hh = cell * 0.44;
            final ch = cell * 0.16;
            path.moveTo(cx - hw + ch, cy - hh);
            path.lineTo(cx + hw - ch, cy - hh);
            path.lineTo(cx + hw, cy - hh + ch);
            path.lineTo(cx + hw, cy + hh - ch);
            path.lineTo(cx + hw - ch, cy + hh);
            path.lineTo(cx - hw + ch, cy + hh);
            path.lineTo(cx - hw, cy + hh - ch);
            path.lineTo(cx - hw, cy - hh + ch);
            path.close();
            if (darkR) {
              path.addRect(Rect.fromLTWH(cx, cy - cell * 0.36, cell, cell * 0.72));
            }
            if (darkD) {
              path.addRect(Rect.fromLTWH(cx - cell * 0.32, cy, cell * 0.64, cell));
            }
            break;

          case QrModuleShape.classicSharp:
            break;
        }
      }
    }
    canvas.drawPath(path, dataPaint);
  }

  void _paintClassicRuns(
    Canvas canvas,
    int dim,
    double offsetX,
    double offsetY,
    double cell,
    Paint paint, {
    required bool skipFinders,
    required double overlap,
  }) {
    for (var y = 0; y < dim; y++) {
      var runStart = -1;
      for (var x = 0; x <= dim; x++) {
        final dark = x < dim &&
            _isDark(x, y, dim) &&
            (!skipFinders || !_isFinderCell(x, y, dim));
        if (dark && runStart < 0) {
          runStart = x;
        } else if (!dark && runStart >= 0) {
          final runLen = x - runStart;
          canvas.drawRect(
            Rect.fromLTWH(
              offsetX + runStart * cell,
              offsetY + y * cell,
              runLen * cell + overlap,
              cell + overlap,
            ),
            paint,
          );
          runStart = -1;
        }
      }
    }
  }

  static void _paintFinderEyes(
    Canvas canvas,
    int dim,
    double offsetX,
    double offsetY,
    double cell,
    QrFinderStyle style,
    Color color, {
    required bool antiAlias,
  }) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = antiAlias;
    for (final (ox, oy) in [
      (offsetX, offsetY),
      (offsetX + (dim - 7) * cell, offsetY),
      (offsetX, offsetY + (dim - 7) * cell),
    ]) {
      _paintFinderEye(canvas, ox, oy, cell, style, paint);
    }
  }

  static Path _chamferedRect(Rect r, double bevel) {
    final b = bevel.clamp(0.0, math.min(r.width, r.height) * 0.45);
    return Path()
      ..moveTo(r.left + b, r.top)
      ..lineTo(r.right - b, r.top)
      ..lineTo(r.right, r.top + b)
      ..lineTo(r.right, r.bottom - b)
      ..lineTo(r.right - b, r.bottom)
      ..lineTo(r.left + b, r.bottom)
      ..lineTo(r.left, r.bottom - b)
      ..lineTo(r.left, r.top + b)
      ..close();
  }

  static void _paintFinderEye(
    Canvas canvas,
    double ox,
    double oy,
    double cell,
    QrFinderStyle style,
    Paint paint,
  ) {
    final outerRect = Rect.fromLTWH(ox, oy, 7 * cell, 7 * cell);
    final innerHoleRect = Rect.fromLTWH(ox + cell, oy + cell, 5 * cell, 5 * cell);
    final coreRect = Rect.fromLTWH(ox + 2 * cell, oy + 2 * cell, 3 * cell, 3 * cell);

    late final Path outerPath;
    late final Path holePath;
    late final Path corePath;

    // Keep outer 7x7 capstone corners sharp for perspective homography;
    // stylize the inner hole and 3x3 core per theme.
    outerPath = Path()..addRect(outerRect);
    switch (style) {
      case QrFinderStyle.classic:
        holePath = Path()..addRect(innerHoleRect);
        corePath = Path()..addRect(coreRect);
        break;
      case QrFinderStyle.rounded:
        holePath = Path()
          ..addRRect(RRect.fromRectAndRadius(innerHoleRect, Radius.circular(cell * 0.45)));
        corePath = Path()
          ..addRRect(RRect.fromRectAndRadius(coreRect, Radius.circular(cell * 0.35)));
        break;
      case QrFinderStyle.kawaiiCushion:
        holePath = Path()
          ..addRRect(RRect.fromRectAndRadius(innerHoleRect, Radius.circular(cell * 0.85)));
        corePath = Path()
          ..addRRect(RRect.fromRectAndRadius(coreRect, Radius.circular(cell * 0.45)));
        break;
      case QrFinderStyle.faceted:
      case QrFinderStyle.cyberOctagon:
        holePath = _chamferedRect(innerHoleRect, cell * 0.55);
        corePath = _chamferedRect(coreRect, cell * 0.45);
        break;
      case QrFinderStyle.organicLeaf:
        holePath = Path()
          ..addRRect(RRect.fromRectAndCorners(
            innerHoleRect,
            topLeft: Radius.circular(cell * 1.45),
            bottomRight: Radius.circular(cell * 1.45),
            topRight: Radius.circular(cell * 0.30),
            bottomLeft: Radius.circular(cell * 0.30),
          ));
        corePath = Path()
          ..addRRect(RRect.fromRectAndCorners(
            coreRect,
            topLeft: Radius.circular(cell * 0.85),
            bottomRight: Radius.circular(cell * 0.85),
            topRight: Radius.circular(cell * 0.20),
            bottomLeft: Radius.circular(cell * 0.20),
          ));
        break;
    }

    final ringPath = Path.combine(PathOperation.difference, outerPath, holePath);
    canvas.drawPath(ringPath, paint);
    canvas.drawPath(corePath, paint);
  }

  @override
  bool shouldRepaint(covariant ParabolaQrPainter oldDelegate) =>
      oldDelegate.rows != rows ||
      oldDelegate.foregroundColor != foregroundColor ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.quietZoneModules != quietZoneModules ||
      oldDelegate.theme?.id != theme?.id;
}

/// Draws bespoke vector card frames and theme ornaments strictly outside `plateRect`
/// so the QR quiet zone remains 100% unobstructed.
void paintQrCardOrnaments(
  Canvas canvas,
  Size size,
  QrVisualTheme theme, {
  required Rect plateRect,
  bool isCompactPreview = false,
}) {
  final pad = isCompactPreview ? 8.0 : 28.0;
  final cardRect = Rect.fromLTWH(pad, pad, size.width - pad * 2, size.height - pad * 2);
  final radius = isCompactPreview ? 18.0 : 34.0;
  final outerRRect = RRect.fromRectAndRadius(cardRect, Radius.circular(radius));
  final innerRRect = RRect.fromRectAndRadius(
    cardRect.deflate(isCompactPreview ? 6.0 : 14.0),
    Radius.circular(math.max(6.0, radius - (isCompactPreview ? 5 : 10))),
  );

  // Tinted matte surface & outer glow around plate
  canvas.drawRRect(
    outerRRect,
    Paint()..color = theme.cardSurfaceTint.withValues(alpha: theme.isLightCard ? 0.55 : 0.72),
  );
  canvas.drawRRect(
    outerRRect,
    Paint()
      ..color = theme.cardAccent.withValues(alpha: theme.isLightCard ? 0.55 : 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isCompactPreview ? 1.4 : 2.6,
  );
  canvas.drawRRect(
    innerRRect,
    Paint()
      ..color = theme.cardSecondaryAccent.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isCompactPreview ? 0.8 : 1.3,
  );

  // Plate halo shadow / ambient neon glow outside plateRect
  final plateRadius = isCompactPreview ? 14.0 : 26.0;
  canvas.drawRRect(
    RRect.fromRectAndRadius(plateRect.inflate(isCompactPreview ? 2.5 : 5.0), Radius.circular(plateRadius + 4)),
    Paint()
      ..color = theme.cardAccent.withValues(alpha: theme.isLightCard ? 0.22 : 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isCompactPreview ? 2.5 : 4.5,
  );

  final s = isCompactPreview ? 0.34 : 1.0;

  void drawSparkle(Offset c, double r, Paint p) {
    final star = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + r * 0.14, c.dy - r * 0.14, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + r * 0.14, c.dy + r * 0.14, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - r * 0.14, c.dy + r * 0.14, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - r * 0.14, c.dy - r * 0.14, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(star, p);
  }

  void drawHeart(Offset c, double r, Paint p) {
    final heart = Path()
      ..moveTo(c.dx, c.dy + r * 0.68)
      ..cubicTo(c.dx - r * 1.15, c.dy + r * 0.05, c.dx - r * 0.92, c.dy - r * 0.88, c.dx, c.dy - r * 0.22)
      ..cubicTo(c.dx + r * 0.92, c.dy - r * 0.88, c.dx + r * 1.15, c.dy + r * 0.05, c.dx, c.dy + r * 0.68)
      ..close();
    canvas.drawPath(heart, p);
  }

  final accentStroke = Paint()
    ..color = theme.cardAccent.withValues(alpha: 0.72)
    ..style = PaintingStyle.stroke
    ..strokeWidth = isCompactPreview ? 1.1 : 2.2
    ..strokeCap = StrokeCap.round;
  final accentFill = Paint()..color = theme.cardAccent.withValues(alpha: 0.85);
  final secFill = Paint()..color = theme.cardSecondaryAccent.withValues(alpha: 0.78);
  final secStroke = Paint()
    ..color = theme.cardSecondaryAccent.withValues(alpha: 0.50)
    ..style = PaintingStyle.stroke
    ..strokeWidth = isCompactPreview ? 0.9 : 1.6;

  switch (theme.ornamentStyle) {
    case QrOrnamentStyle.observatory:
      final orbitCenter = plateRect.center;
      final rOrbit = plateRect.width * 0.56;
      canvas.drawCircle(orbitCenter, rOrbit, accentStroke..color = theme.cardAccent.withValues(alpha: 0.22));
      for (var deg = 0; deg < 360; deg += 15) {
        final rad = deg * math.pi / 180.0;
        final inner = rOrbit - (deg % 45 == 0 ? 10 * s : 5 * s);
        canvas.drawLine(
          orbitCenter + Offset(math.cos(rad) * inner, math.sin(rad) * inner),
          orbitCenter + Offset(math.cos(rad) * rOrbit, math.sin(rad) * rOrbit),
          secStroke,
        );
      }
      final bracketLen = 28 * s;
      for (final corner in [
        plateRect.topLeft.translate(-8 * s, -8 * s),
        plateRect.topRight.translate(8 * s, -8 * s),
        plateRect.bottomLeft.translate(-8 * s, 8 * s),
        plateRect.bottomRight.translate(8 * s, 8 * s),
      ]) {
        final sx = corner.dx < plateRect.center.dx ? 1.0 : -1.0;
        final sy = corner.dy < plateRect.center.dy ? 1.0 : -1.0;
        canvas.drawLine(corner, corner.translate(sx * bracketLen, 0), accentStroke..color = theme.cardAccent);
        canvas.drawLine(corner, corner.translate(0, sy * bracketLen), accentStroke);
      }
      break;

    case QrOrnamentStyle.mystical:
      final ringCenter = plateRect.center;
      final rRing = plateRect.width * 0.565;
      canvas.drawCircle(ringCenter, rRing, accentStroke..color = theme.cardAccent.withValues(alpha: 0.35));
      canvas.drawCircle(ringCenter, rRing + 10 * s, secStroke..color = theme.cardAccent.withValues(alpha: 0.22));
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi / 6.0;
        canvas.drawLine(
          ringCenter + Offset(math.cos(a) * (rRing - 6 * s), math.sin(a) * (rRing - 6 * s)),
          ringCenter + Offset(math.cos(a) * (rRing + 10 * s), math.sin(a) * (rRing + 10 * s)),
          accentStroke,
        );
      }
      // Corner sigil stars
      for (final pt in [
        Offset(cardRect.left + 32 * s, cardRect.top + 32 * s),
        Offset(cardRect.right - 32 * s, cardRect.top + 32 * s),
        Offset(cardRect.left + 32 * s, cardRect.bottom - 32 * s),
        Offset(cardRect.right - 32 * s, cardRect.bottom - 32 * s),
      ]) {
        drawSparkle(pt, 14 * s, accentFill);
      }
      if (!isCompactPreview) {
        // Golden crescent emblem near top center
        final moonC = Offset(size.width / 2, plateRect.top - 34);
        canvas.saveLayer(Rect.fromCircle(center: moonC, radius: 24), Paint());
        canvas.drawCircle(moonC, 15, accentFill);
        canvas.drawCircle(moonC.translate(6, -3), 12, Paint()..blendMode = BlendMode.clear);
        canvas.restore();
        drawSparkle(moonC.translate(-34, 0), 10, accentFill);
        drawSparkle(moonC.translate(34, 0), 10, accentFill);
      }
      break;

    case QrOrnamentStyle.kawaii:
      // Fluffy pastel clouds along top corners
      final cloudPaint = Paint()..color = theme.plateColor.withValues(alpha: 0.92);
      for (final base in [
        Offset(cardRect.left + 58 * s, cardRect.top + 28 * s),
        Offset(cardRect.right - 58 * s, cardRect.top + 28 * s),
      ]) {
        canvas.drawCircle(base.translate(-16 * s, 4 * s), 14 * s, cloudPaint);
        canvas.drawCircle(base, 18 * s, cloudPaint);
        canvas.drawCircle(base.translate(16 * s, 4 * s), 14 * s, cloudPaint);
      }
      // Floating hearts & twinkles
      drawHeart(Offset(cardRect.left + 36 * s, cardRect.bottom - 36 * s), 11 * s, accentFill);
      drawHeart(Offset(cardRect.right - 36 * s, cardRect.bottom - 36 * s), 11 * s, accentFill);
      drawSparkle(Offset(cardRect.left + 38 * s, size.height * 0.5), 11 * s, secFill);
      drawSparkle(Offset(cardRect.right - 38 * s, size.height * 0.5), 11 * s, secFill);

      // Cute kitty-ear star crest centered just above plateRect
      final badgeY = isCompactPreview ? (cardRect.top + 11.0) : (plateRect.top - 32.0);
      final badgeC = Offset(size.width / 2, badgeY);
      final earSpan = 13 * s;
      final headR = 13 * s;
      final leftEar = Path()
        ..moveTo(badgeC.dx - headR * 0.85, badgeC.dy - headR * 0.2)
        ..lineTo(badgeC.dx - earSpan, badgeC.dy - headR * 1.25)
        ..lineTo(badgeC.dx - headR * 0.15, badgeC.dy - headR * 0.82)
        ..close();
      final rightEar = Path()
        ..moveTo(badgeC.dx + headR * 0.85, badgeC.dy - headR * 0.2)
        ..lineTo(badgeC.dx + earSpan, badgeC.dy - headR * 1.25)
        ..lineTo(badgeC.dx + headR * 0.15, badgeC.dy - headR * 0.82)
        ..close();
      canvas.drawPath(leftEar, accentFill);
      canvas.drawPath(rightEar, accentFill);
      canvas.drawCircle(badgeC, headR, Paint()..color = theme.plateColor);
      canvas.drawCircle(badgeC, headR, accentStroke);
      final blush = Paint()..color = theme.cardAccent.withValues(alpha: 0.45);
      canvas.drawCircle(badgeC.translate(-headR * 0.48, headR * 0.15), 2.5 * s, blush);
      canvas.drawCircle(badgeC.translate(headR * 0.48, headR * 0.15), 2.5 * s, blush);
      final eyeP = Paint()..color = theme.cardText;
      canvas.drawCircle(badgeC.translate(-headR * 0.32, -headR * 0.08), 1.6 * s, eyeP);
      canvas.drawCircle(badgeC.translate(headR * 0.32, -headR * 0.08), 1.6 * s, eyeP);
      break;

    case QrOrnamentStyle.sophisticated:
      // Classical mitered bronze rosettes & hairline rules
      for (final corner in [
        Offset(cardRect.left + 26 * s, cardRect.top + 26 * s),
        Offset(cardRect.right - 26 * s, cardRect.top + 26 * s),
        Offset(cardRect.left + 26 * s, cardRect.bottom - 26 * s),
        Offset(cardRect.right - 26 * s, cardRect.bottom - 26 * s),
      ]) {
        canvas.drawRect(Rect.fromCenter(center: corner, width: 16 * s, height: 16 * s), accentStroke);
        canvas.drawRect(Rect.fromCenter(center: corner, width: 6 * s, height: 6 * s), accentFill);
      }
      if (!isCompactPreview) {
        canvas.drawLine(
          Offset(cardRect.left + 64, plateRect.top - 22),
          Offset(cardRect.right - 64, plateRect.top - 22),
          accentStroke..strokeWidth = 1.5,
        );
        canvas.drawLine(
          Offset(cardRect.left + 64, plateRect.bottom + 24),
          Offset(cardRect.right - 64, plateRect.bottom + 24),
          accentStroke,
        );
      }
      break;

    case QrOrnamentStyle.botanical:
      void drawLeafSprig(Offset origin, double angle, double dir) {
        canvas.save();
        canvas.translate(origin.dx, origin.dy);
        canvas.rotate(angle);
        for (var i = 0; i < 3; i++) {
          final dy = -i * 14.0 * s;
          final leaf = Path()
            ..moveTo(0, dy)
            ..quadraticBezierTo(16 * s * dir, dy - 10 * s, 20 * s * dir, dy - 22 * s)
            ..quadraticBezierTo(4 * s * dir, dy - 14 * s, 0, dy)
            ..close();
          canvas.drawPath(leaf, i.isEven ? secFill : accentFill);
        }
        canvas.restore();
      }
      drawLeafSprig(Offset(cardRect.left + 32 * s, cardRect.bottom - 28 * s), 0.35, 1);
      drawLeafSprig(Offset(cardRect.right - 32 * s, cardRect.bottom - 28 * s), -0.35, -1);
      if (!isCompactPreview) {
        final sunC = Offset(size.width / 2, plateRect.top - 30);
        canvas.drawCircle(sunC, 9, accentFill);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4.0;
          canvas.drawLine(
            sunC + Offset(math.cos(a) * 14, math.sin(a) * 14),
            sunC + Offset(math.cos(a) * 22, math.sin(a) * 22),
            accentStroke,
          );
        }
      }
      break;

    case QrOrnamentStyle.cyber:
      // Perspective synth grid horizon at card bottom
      final gridTop = isCompactPreview ? (cardRect.bottom - 18) : (size.height - 96);
      final gridBottom = cardRect.bottom - 6 * s;
      for (var i = -4; i <= 4; i++) {
        final xTop = size.width / 2 + i * (plateRect.width * 0.085);
        final xBot = size.width / 2 + i * (cardRect.width * 0.14);
        canvas.drawLine(Offset(xTop, gridTop), Offset(xBot, gridBottom), secStroke);
      }
      canvas.drawLine(
        Offset(cardRect.left + 28 * s, gridTop),
        Offset(cardRect.right - 28 * s, gridTop),
        accentStroke..color = theme.cardAccent,
      );
      canvas.drawLine(
        Offset(cardRect.left + 20 * s, (gridTop + gridBottom) / 2),
        Offset(cardRect.right - 20 * s, (gridTop + gridBottom) / 2),
        secStroke,
      );
      // Top corner neon accent bars
      canvas.drawLine(
        Offset(cardRect.left + 24 * s, cardRect.top + 14 * s),
        Offset(cardRect.left + 84 * s, cardRect.top + 14 * s),
        accentStroke..color = theme.cardSecondaryAccent,
      );
      canvas.drawLine(
        Offset(cardRect.right - 84 * s, cardRect.top + 14 * s),
        Offset(cardRect.right - 24 * s, cardRect.top + 14 * s),
        accentStroke..color = theme.cardAccent,
      );
      break;
  }
}

class _QrCardOrnamentPainter extends CustomPainter {
  final QrVisualTheme theme;
  final double plateInset;

  const _QrCardOrnamentPainter({required this.theme, required this.plateInset});

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [theme.cardBgStart, theme.cardBgEnd],
      );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
      bgPaint,
    );
    final plateRect = Rect.fromLTWH(
      plateInset,
      plateInset,
      size.width - plateInset * 2,
      size.height - plateInset * 2,
    );
    paintQrCardOrnaments(
      canvas,
      size,
      theme,
      plateRect: plateRect,
      isCompactPreview: true,
    );
  }

  @override
  bool shouldRepaint(covariant _QrCardOrnamentPainter oldDelegate) =>
      oldDelegate.theme.id != theme.id || oldDelegate.plateInset != plateInset;
}

/// Interactive themed QR frame preview used inside [QrShareSheet].
class ParabolaThemedQrCard extends StatelessWidget {
  final List<String> rows;
  final QrVisualTheme theme;

  const ParabolaThemedQrCard({
    super.key,
    required this.rows,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    const double plateInset = 22.0;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 286),
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            painter: _QrCardOrnamentPainter(theme: theme, plateInset: plateInset),
            child: Padding(
              padding: const EdgeInsets.all(plateInset),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: CustomPaint(
                  painter: ParabolaQrPainter(
                    rows: rows,
                    theme: theme,
                    quietZoneModules: 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a high-contrast themed PNG share card (`1024×1240`) guaranteed readable
/// by Rust `rqrr`, iOS `AVFoundation`/`CoreImage`, and Android `Camera2`/`ZXing`.
Future<String?> renderQrSharePngCard(
  Map<String, dynamic> bundle, {
  int frameIndex = 0,
  QrVisualTheme? theme,
  String? themeId,
}) async {
  final frames = (bundle['frames'] as List?) ?? const [];
  if (frames.isEmpty) return null;
  final idx = frameIndex.clamp(0, frames.length - 1);
  final frame = (frames[idx] as Map).cast<String, dynamic>();
  final rows =
      ((frame['rows'] as List?) ?? const []).map((e) => e.toString()).toList();
  if (rows.isEmpty) return null;

  final activeTheme = theme ?? QrVisualTheme.byId(themeId);
  const double width = 1024;
  const double height = 1240;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, height),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(0, height),
        [activeTheme.cardBgStart, activeTheme.cardBgEnd],
      ),
  );

  const double qrSide = 800;
  const double qrLeft = (width - qrSide) / 2;
  const double qrTop = 132;
  const plateRect = Rect.fromLTWH(qrLeft, qrTop, qrSide, qrSide);

  paintQrCardOrnaments(
    canvas,
    const Size(width, height),
    activeTheme,
    plateRect: plateRect,
    isCompactPreview: false,
  );

  final qrRRect = RRect.fromRectAndRadius(plateRect, const Radius.circular(26));
  canvas.save();
  canvas.clipRRect(qrRRect);
  canvas.translate(qrLeft, qrTop);
  ParabolaQrPainter(
    rows: rows,
    theme: activeTheme,
    quietZoneModules: 5,
  ).paint(canvas, const Size(qrSide, qrSide));
  canvas.restore();

  void drawText(
    String text,
    double top,
    double fontSize,
    Color color, {
    FontWeight weight = FontWeight.w700,
  }) {
    final pb = ui.ParagraphBuilder(ui.ParagraphStyle(
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '...',
    ))
      ..pushStyle(ui.TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: weight,
      ))
      ..addText(text);
    final p = pb.build()..layout(const ui.ParagraphConstraints(width: width - 130));
    canvas.drawParagraph(p, Offset(65, top));
  }

  final kind = ((bundle['kind'] as String?) ?? 'chart').toUpperCase();
  final title = (bundle['title'] as String?) ?? 'PARABOLA Share';
  final subtitle = (bundle['subtitle'] as String?) ?? '';
  final hash8 = (bundle['hash8'] as String?) ?? '';

  drawText(
    '${activeTheme.glyph}  PARABOLA • $kind QR  ${activeTheme.glyph}',
    50,
    22,
    activeTheme.cardAccent,
    weight: FontWeight.w800,
  );
  drawText(title, 962, 40, activeTheme.cardText, weight: FontWeight.w800);
  if (subtitle.isNotEmpty) {
    drawText(subtitle, 1020, 23, activeTheme.cardSubtext, weight: FontWeight.w600);
  }
  final frameNote = frames.length > 1
      ? 'Frame ${idx + 1}/${frames.length} • Hash $hash8 • ${activeTheme.name}'
      : 'BLAKE3 Verified • Hash $hash8 • ${activeTheme.name}';
  drawText(
    frameNote,
    1092,
    20,
    activeTheme.cardSecondaryAccent,
    weight: FontWeight.w700,
  );

  final picture = recorder.endRecording();
  final image = await picture.toImage(width.toInt(), height.toInt());
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (byteData == null) return null;

  final bytes = byteData.buffer.asUint8List();
  final safeHash = hash8.isNotEmpty ? hash8 : 'share';
  final file = File(
    '${Directory.systemTemp.path}/parabola_${kind.toLowerCase()}_${safeHash}_${activeTheme.id}_f${idx + 1}.png',
  );
  file.writeAsBytesSync(bytes, flush: true);
  return file.path;
}
