import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';

/// Shows the first-install welcome tour. Returns `true` when the visitor
/// completed the tour, `false` when they skipped it, and `null` if it was
/// dismissed by the system.
Future<bool?> showWelcomeFlow(
  BuildContext context, {
  bool force = false,
}) {
  if (!force && AppThemeController.instance.investigatorProfile.welcomeCompleted) {
    return Future<bool?>.value(false);
  }
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: l10nOf(context).profileWelcomeTitle,
    routeSettings: const RouteSettings(name: '/welcome'),
    barrierColor: AppTheme.background.withValues(alpha: 0.92),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (context, animation, secondaryAnimation) =>
        const WelcomeFlowScreen(),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// A six-panel guided introduction to horoscopic astrology, built to be
/// readable on a phone, pleasant on a desktop, and entirely offline.
class WelcomeFlowScreen extends StatefulWidget {
  const WelcomeFlowScreen({super.key});

  @override
  State<WelcomeFlowScreen> createState() => _WelcomeFlowScreenState();
}

class _WelcomeFlowScreenState extends State<WelcomeFlowScreen>
    with SingleTickerProviderStateMixin {
  static const int _pageCount = 6;

  final PageController _pageController = PageController();
  late final AnimationController _orbit;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _orbit = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 48),
    );
    if (!AppThemeController.instance.reduceMotionActive) {
      _orbit.repeat();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _orbit.dispose();
    super.dispose();
  }

  void _finish(bool completed) {
    Navigator.of(context).pop(completed);
  }

  void _next() {
    if (_page >= _pageCount - 1) {
      _finish(true);
      return;
    }
    if (AppThemeController.instance.reduceMotionActive) {
      _pageController.jumpToPage(_page + 1);
      return;
    }
    _pageController.nextPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  void _previous() {
    if (_page == 0) return;
    if (AppThemeController.instance.reduceMotionActive) {
      _pageController.jumpToPage(_page - 1);
      return;
    }
    _pageController.previousPage(
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final pages = <_WelcomePage>[
      _WelcomePage(
        glyph: '☉',
        title: l10n.welcomePage1Title,
        body: l10n.welcomePage1Body,
        accent: AppTheme.gold,
      ),
      _WelcomePage(
        glyph: '♈',
        title: l10n.welcomePage2Title,
        body: l10n.welcomePage2Body,
        accent: AppTheme.secondary,
      ),
      _WelcomePage(
        glyph: '☽',
        title: l10n.welcomePage3Title,
        body: l10n.welcomePage3Body,
        accent: AppTheme.primary,
      ),
      _WelcomePage(
        glyph: '↺',
        title: l10n.welcomePage4Title,
        body: l10n.welcomePage4Body,
        accent: AppTheme.gold,
      ),
      _WelcomePage(
        glyph: '✶',
        title: l10n.welcomePage5Title,
        body: l10n.welcomePage5Body,
        accent: AppTheme.secondary,
      ),
      _WelcomePage(
        glyph: '⌂',
        title: l10n.welcomePage6Title,
        body: l10n.welcomePage6Body,
        accent: AppTheme.primary,
      ),
    ];

    return Scaffold(
      key: const Key('welcome_flow'),
      backgroundColor: Colors.transparent,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppTheme.background,
              AppTheme.surface,
              AppTheme.background,
            ],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _StarFieldPainter(
                    accent: AppTheme.secondary,
                    seed: 4217,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Shortcuts(
                shortcuts: const <ShortcutActivator, Intent>{
                  SingleActivator(LogicalKeyboardKey.arrowRight):
                      _NextPageIntent(),
                  SingleActivator(LogicalKeyboardKey.arrowLeft):
                      _PreviousPageIntent(),
                },
                child: Actions(
                  actions: <Type, Action<Intent>>{
                    _NextPageIntent: CallbackAction<_NextPageIntent>(
                      onInvoke: (_) {
                        _next();
                        return null;
                      },
                    ),
                    _PreviousPageIntent: CallbackAction<_PreviousPageIntent>(
                      onInvoke: (_) {
                        _previous();
                        return null;
                      },
                    ),
                  },
                  child: Focus(
                    autofocus: true,
                    skipTraversal: true, // holds the keys for the page; not a stop itself
                    child: Column(
                      children: [
                        _TopBar(
                          l10n: l10n,
                          onSkip: () => _finish(false),
                        ),
                        Expanded(
                          child: PageView.builder(
                            key: const Key('welcome_page_view'),
                            controller: _pageController,
                            itemCount: pages.length,
                            onPageChanged: (i) => setState(() => _page = i),
                            itemBuilder: (context, index) {
                              final page = pages[index];
                              return _WelcomePageView(
                                page: page,
                                index: index,
                                orbit: _orbit,
                              );
                            },
                          ),
                        ),
                        _BottomBar(
                          l10n: l10n,
                          page: _page,
                          pageCount: pages.length,
                          onNext: _next,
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
    );
  }
}

class _WelcomePage {
  final String glyph;
  final String title;
  final String body;
  final Color accent;

  const _WelcomePage({
    required this.glyph,
    required this.title,
    required this.body,
    required this.accent,
  });
}

class _TopBar extends StatelessWidget {
  final AppLocalizations l10n;
  final VoidCallback onSkip;

  const _TopBar({required this.l10n, required this.onSkip});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 16, 4),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: AppTheme.gold,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppTheme.gold.withValues(alpha: 0.55),
                  blurRadius: 12,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'PARABOLA',
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 3.2,
            ),
          ),
          const Spacer(),
          TextButton(
            key: const Key('welcome_skip_btn'),
            onPressed: onSkip,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.textMuted,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            child: Text(l10n.welcomeSkip),
          ),
        ],
      ),
    );
  }
}

class _WelcomePageView extends StatelessWidget {
  final _WelcomePage page;
  final int index;
  final Animation<double> orbit;

  const _WelcomePageView({
    required this.page,
    required this.index,
    required this.orbit,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 620;
        final stageSize = math.min(
          constraints.maxWidth * 0.72,
          compact ? 220.0 : 300.0,
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: stageSize,
                    height: stageSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _SkyPainter(
                                orbit: orbit,
                                stage: index,
                                accent: page.accent,
                                secondary: AppTheme.secondary,
                                gold: AppTheme.gold,
                              ),
                              willChange: true,
                            ),
                          ),
                        ),
                        Text(
                          page.glyph,
                          style: TextStyle(
                            fontFamily: 'AstroSymbols',
                            color: page.accent,
                            fontSize: stageSize * 0.23,
                            height: 1,
                            shadows: [
                              Shadow(
                                color: page.accent.withValues(alpha: 0.5),
                                blurRadius: 24,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: compact ? 12 : 22),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          page.title,
                          key: Key('welcome_title_$index'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: compact ? 22 : 28,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        page.body,
                        key: Key('welcome_body_$index'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: compact ? 13.5 : 15,
                          height: 1.55,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BottomBar extends StatelessWidget {
  final AppLocalizations l10n;
  final int page;
  final int pageCount;
  final VoidCallback onNext;

  const _BottomBar({
    required this.l10n,
    required this.page,
    required this.pageCount,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final last = page == pageCount - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 22),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < pageCount; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    width: i == page ? 24 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == page
                          ? AppTheme.gold
                          : AppTheme.textMuted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: const Key('welcome_next_btn'),
            onPressed: onNext,
            style: FilledButton.styleFrom(
              backgroundColor: last ? AppTheme.gold : AppTheme.primary,
              foregroundColor: last ? AppTheme.background : AppTheme.text,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  last ? l10n.welcomeBegin : l10n.welcomeNext,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  last ? PIcons.auto_awesome_rounded : PIcons.chevron_right_rounded,
                  size: 18,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  final Animation<double> orbit;
  final int stage;
  final Color accent;
  final Color secondary;
  final Color gold;

  _SkyPainter({
    required this.orbit,
    required this.stage,
    required this.accent,
    required this.secondary,
    required this.gold,
  }) : super(repaint: orbit);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.5;
    final t = orbit.value;
    final angle = t * math.pi * 2;

    final glowRect = Rect.fromCircle(center: center, radius: radius);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: 0.20),
          accent.withValues(alpha: 0.06),
          Colors.transparent,
        ],
        stops: const [0.0, 0.42, 1.0],
      ).createShader(glowRect);
    canvas.drawCircle(center, radius, glow);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = accent.withValues(alpha: 0.28);
    final faintPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = secondary.withValues(alpha: 0.20);

    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(center, radius * (0.34 + i * 0.17), i.isEven ? faintPaint : ringPaint);
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final tickPaint = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: 0.50);
    final tickCount = stage == 1 ? 12 : 24;
    for (var i = 0; i < tickCount; i++) {
      final a = (i / tickCount) * math.pi * 2;
      final inner = radius * 0.86;
      final outer = radius * (i % 3 == 0 ? 0.94 : 0.90);
      canvas.drawLine(
        Offset(math.cos(a) * inner, math.sin(a) * inner),
        Offset(math.cos(a) * outer, math.sin(a) * outer),
        tickPaint,
      );
    }

    if (stage == 2 || stage == 4) {
      final dotPaint = Paint()..color = accent.withValues(alpha: 0.75);
      for (var i = 0; i < 7; i++) {
        final a = (i / 7) * math.pi * 2;
        final r = radius * 0.62;
        canvas.drawCircle(
          Offset(math.cos(a) * r, math.sin(a) * r),
          i.isEven ? 4.2 : 2.6,
          dotPaint,
        );
      }
    }

    if (stage == 3) {
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = gold.withValues(alpha: 0.65);
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius * 0.55),
        -math.pi * 0.35,
        math.pi * 0.7,
        false,
        arcPaint,
      );
      final marker = Offset(
        math.cos(-math.pi * 0.35) * radius * 0.55,
        math.sin(-math.pi * 0.35) * radius * 0.55,
      );
      canvas.drawCircle(marker, 5.2, Paint()..color = gold);
    }

    if (stage == 5) {
      final shield = Path();
      final w = radius * 0.34;
      final h = radius * 0.42;
      shield.moveTo(0, -h);
      shield.lineTo(w, -h * 0.45);
      shield.quadraticBezierTo(w, h * 0.62, 0, h);
      shield.quadraticBezierTo(-w, h * 0.62, -w, -h * 0.45);
      shield.close();
      canvas.drawPath(
        shield,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..color = secondary.withValues(alpha: 0.55),
      );
    }

    canvas.restore();

    // A soft horizon line and a few anchored stars keep the composition from
    // feeling mechanical as the rings rotate.
    final horizon = Paint()
      ..strokeWidth = 0.8
      ..color = secondary.withValues(alpha: 0.16);
    canvas.drawLine(
      Offset(size.width * 0.08, size.height * 0.82),
      Offset(size.width * 0.92, size.height * 0.82),
      horizon,
    );
    final starPaint = Paint()..color = gold.withValues(alpha: 0.45);
    for (final (fx, fy, r) in const [
      (0.18, 0.27, 1.2),
      (0.80, 0.31, 1.6),
      (0.88, 0.70, 1.0),
      (0.12, 0.68, 1.4),
    ]) {
      canvas.drawCircle(
        Offset(size.width * fx, size.height * fy),
        r,
        starPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter oldDelegate) =>
      oldDelegate.stage != stage ||
      oldDelegate.accent != accent ||
      oldDelegate.secondary != secondary;
}

class _StarFieldPainter extends CustomPainter {
  final Color accent;
  final int seed;

  _StarFieldPainter({required this.accent, required this.seed});

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final paint = Paint();
    for (var i = 0; i < 90; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final r = random.nextDouble() * 1.25 + 0.25;
      paint.color = accent.withValues(alpha: random.nextDouble() * 0.20 + 0.04);
      canvas.drawCircle(Offset(x, y), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarFieldPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.seed != seed;
}

class _NextPageIntent extends Intent {
  const _NextPageIntent();
}

class _PreviousPageIntent extends Intent {
  const _PreviousPageIntent();
}
