import 'package:flutter/material.dart';

import '../../screens/chart_wheel_painter.dart';
import 'studio_templates.dart';

/// Poster looks for slides. Fixed colours (not the app theme), so a post
/// looks the same whoever makes it; each is checked for 4.5:1 text contrast.
enum StudioLook {
  cosmic('Cosmic', [Color(0xFF17123A), Color(0xFF05040F)], Color(0xFFF7F3FF),
      Color(0xFFC9C2E8)),
  daylight('Daylight', [Color(0xFFFFF4E6), Color(0xFFFFE1D6)], Color(0xFF221A2E),
      Color(0xFF4F4560)),
  neon('Neon', [Color(0xFF000000), Color(0xFF0B0B14)], Color(0xFFFFFFFF),
      Color(0xFFB8B8D0));

  final String label;
  final List<Color> background;
  final Color text;
  final Color muted;
  const StudioLook(this.label, this.background, this.text, this.muted);

  /// Accent per element; strong enough to read as large text on this look.
  Color accent(String element) => switch ((this, element)) {
        (StudioLook.daylight, 'fire') => const Color(0xFF9A3412),
        (StudioLook.daylight, 'earth') => const Color(0xFF3F6212),
        (StudioLook.daylight, 'air') => const Color(0xFF155E75),
        (StudioLook.daylight, _) => const Color(0xFF6D28D9),
        (StudioLook.neon, 'fire') => const Color(0xFFFF4FA3),
        (StudioLook.neon, 'earth') => const Color(0xFFB6FF3B),
        (StudioLook.neon, 'air') => const Color(0xFF3BE8FF),
        (StudioLook.neon, _) => const Color(0xFFB18CFF),
        (_, 'fire') => const Color(0xFFFFB35C),
        (_, 'earth') => const Color(0xFFA8E07A),
        (_, 'air') => const Color(0xFF8FD8FF),
        (_, _) => const Color(0xFFC6B4FF),
      };
}

/// The slide's design space; exports render at exactly this size.
const Size kSlideSize = Size(1080, 1920);

/// One slide, laid out in a fixed 1080×1920 design space and scaled to fit,
/// so the preview and the exported PNG are identical.
class StudioSlideView extends StatelessWidget {
  final StudioSlide slide;
  final StudioLook look;
  final StudioSubject? wheelSubject; // cover wheel, when available
  final bool showTag;
  final int index;
  final int count;

  const StudioSlideView({
    super.key,
    required this.slide,
    required this.look,
    this.wheelSubject,
    this.showTag = true,
    this.index = 0,
    this.count = 1,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      child: SizedBox.fromSize(
        size: kSlideSize,
        // Fixed text scale: the slide is an image, not a reading surface.
        child: MediaQuery(
          data: const MediaQueryData(size: kSlideSize, textScaler: TextScaler.noScaling),
          child: DefaultTextStyle(
            style: TextStyle(
                fontFamily: 'Inter', color: look.text, decoration: TextDecoration.none),
            child: _canvas(),
          ),
        ),
      ),
    );
  }

  Widget _canvas() {
    final accent = look.accent(slide.element);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: look.background,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(96, 140, 96, 110),
      child: Stack(
        children: [
          // Soft accent glow, decorative only.
          Positioned(
            right: -260,
            top: -200,
            child: Container(
              width: 760,
              height: 760,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  accent.withValues(alpha: 0.28),
                  accent.withValues(alpha: 0.0),
                ]),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (slide.eyebrow.isNotEmpty)
                Text(slide.eyebrow,
                    style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 6,
                        color: accent)),
              const SizedBox(height: 36),
              Expanded(child: _body(accent)),
              _footer(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body(Color accent) {
    switch (slide.kind) {
      case SlideKind.cover:
        final s = wheelSubject;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(slide.headline,
                style: const TextStyle(
                    fontSize: 132, fontWeight: FontWeight.w800, height: 1.02,
                    letterSpacing: -3)),
            if (slide.caption.isNotEmpty) ...[
              const SizedBox(height: 32),
              Text(slide.caption,
                  style: TextStyle(fontSize: 48, color: look.muted, height: 1.25)),
            ],
            const Spacer(),
            if (s != null && s.planetLon.isNotEmpty)
              Center(
                child: SizedBox.square(
                  dimension: 820,
                  child: CustomPaint(
                    painter: ChartWheelPainter(
                      [
                        for (final e in s.planetLon.entries)
                          {'name': e.key, 'lon': e.value},
                      ],
                      s.cusps,
                      showAspects: false,
                      showLots: false,
                      showDegreeIndicators: false,
                    ),
                  ),
                ),
              ),
            const Spacer(),
          ],
        );
      case SlideKind.placement:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(),
            Text(slide.glyph,
                style: TextStyle(
                    fontFamily: 'AstroSymbols', fontSize: 380, height: 1, color: accent)),
            const SizedBox(height: 40),
            Text(slide.headline,
                style: const TextStyle(
                    fontSize: 120, fontWeight: FontWeight.w800, height: 1.02,
                    letterSpacing: -2)),
            const SizedBox(height: 44),
            Text(slide.caption,
                style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w600, height: 1.2)),
            const SizedBox(height: 40),
            Text(slide.footnote,
                style: TextStyle(fontSize: 44, color: look.muted, letterSpacing: 1)),
            const Spacer(flex: 2),
          ],
        );
      case SlideKind.aspect:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(),
            Text(slide.headline,
                style: TextStyle(
                    fontSize: 104, fontWeight: FontWeight.w800, height: 1.12,
                    color: look.text)),
            const SizedBox(height: 56),
            Text(slide.caption,
                style: TextStyle(
                    fontSize: 64, fontWeight: FontWeight.w600, height: 1.2, color: accent)),
            const SizedBox(height: 36),
            Text(slide.footnote, style: TextStyle(fontSize: 44, color: look.muted)),
            const Spacer(flex: 2),
          ],
        );
      case SlideKind.outro:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(),
            Text(slide.headline,
                style: const TextStyle(
                    fontSize: 128, fontWeight: FontWeight.w800, height: 1.02,
                    letterSpacing: -2)),
            const SizedBox(height: 48),
            Text(slide.caption,
                style: TextStyle(fontSize: 60, color: accent, fontWeight: FontWeight.w600)),
            const Spacer(flex: 2),
            if (showTag)
              Text(slide.footnote, style: TextStyle(fontSize: 40, color: look.muted)),
          ],
        );
    }
  }

  Widget _footer() => Row(
        children: [
          if (showTag)
            Text('PARABOLA',
                style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 8,
                    color: look.muted)),
          const Spacer(),
          if (count > 1)
            Text('${index + 1} / $count',
                style: TextStyle(fontSize: 34, color: look.muted)),
        ],
      );
}
