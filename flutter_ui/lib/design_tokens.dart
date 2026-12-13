
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// PARABOLA design tokens.
///
/// Single source of truth for typography, spacing, radii, motion, depth and
/// tap targets. Every widget that needs a number should take it from here
/// instead of hardcoding one. Rationale and measurements live in
/// `docs/UI_DESIGN_REVIEW.md`.
///
/// Rules (enforced by `tool/check_design_tokens.sh`):
///  * 8 type roles, no ad-hoc sizes outside `chart_wheel_painter.dart`.
///  * 11 pt is the hard floor for text; 12 pt for anything sentence-like.
///  * Spacing lives on a 4 pt grid.
///  * 4 radii by role (plus the pill).
///  * 3 motion durations, 2 curves.
///  * Touch hit targets are ≥ 44 pt; pointer ≥ 36 pt.

// ─────────────────────────────────────────────────────────────────────────────
// Density
// ─────────────────────────────────────────────────────────────────────────────

/// Two densities, chosen by input class rather than per-widget taste:
/// pointer platforms (desktop/web) stay compact; touch platforms gain
/// +2 pt on reading roles and reach the 44 pt hit minimum.
class AppDensity {
  const AppDensity._();

  static const double touchTarget = 44.0;
  static const double pointerTarget = 36.0;
  static const double minimumVisual = 18.0;

  static bool isTouch(BuildContext context) {
    switch (Theme.of(context).platform) {
      case TargetPlatform.iOS:
      case TargetPlatform.android:
        return true;
      default:
        return false;
    }
  }

  /// Extra points applied to reading roles on touch platforms.
  static double typeDelta(BuildContext context) => isTouch(context) ? 2.0 : 0.0;

  /// Minimum square hit area for an icon-only control.
  static double hit(BuildContext context) =>
      isTouch(context) ? touchTarget : pointerTarget;

  /// Minimum height for a tappable list row.
  static double row(BuildContext context) => isTouch(context) ? 52.0 : 44.0;

  /// Smallest tap area on touch screens: 48, which meets both Android's
  /// 48 dp and Apple's 44 pt. Desktop has none (a mouse is precise).
  static double minTap(BuildContext context) => isTouch(context) ? 48.0 : 0.0;

  /// Use instead of `VisualDensity.compact`: compact for a mouse, standard on
  /// touch screens so Material controls keep their 48 dp / 44 pt targets.
  static VisualDensity get compact => switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => VisualDensity.standard,
        _ => VisualDensity.compact,
      };
}

// ─────────────────────────────────────────────────────────────────────────────
// Typography
// ─────────────────────────────────────────────────────────────────────────────

/// The eight type roles. Colours are intentionally omitted so a role can be
/// used inside a button, a card or a sheet without fighting its context:
/// add `.copyWith(color: …)` at the call site.
class AppText {
  const AppText._();

  /// Hero numerals (Here & Now, big degrees).
  static TextStyle display(BuildContext c) =>
      _style(c, 28, FontWeight.w700, -0.6, 1.12);

  /// Screen and card titles.
  static TextStyle title(BuildContext c) =>
      _style(c, 17, FontWeight.w600, -0.2, 1.2);

  /// Row titles, planet names, section headers.
  static TextStyle headline(BuildContext c) =>
      _style(c, 15, FontWeight.w600, -0.1, 1.25);

  /// Prose: notes, descriptions, narration.
  static TextStyle body(BuildContext c) =>
      _style(c, 13, FontWeight.w400, 0, 1.4);

  /// Dates, places, metadata.
  static TextStyle caption(BuildContext c) =>
      _style(c, 12, FontWeight.w500, 0, 1.35);

  /// Chips, badges, tab labels. Never prose.
  static TextStyle micro(BuildContext c) =>
      _style(c, 11, FontWeight.w600, 0.3, 1.2);

  /// Degree / minute / speed columns. Always tabular.
  static TextStyle data(BuildContext c) => _style(
    c,
    13,
    FontWeight.w500,
    0,
    1.2,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Hacker theme and raw diagnostics.
  static TextStyle mono(BuildContext c) =>
      _style(c, 12, FontWeight.w500, 0, 1.2).copyWith(
        fontFamily: 'monospace',
        fontFamilyFallback: const ['monospace', 'Courier New'],
      );

  static TextStyle _style(
    BuildContext c,
    double pointerSize,
    FontWeight weight,
    double tracking,
    double height,
  ) => TextStyle(
    fontSize: pointerSize + AppDensity.typeDelta(c),
    fontWeight: weight,
    letterSpacing: tracking,
    height: height,
  );

  /// Pointer-density sizes, for `ThemeData.textTheme` where no context exists.
  static const Map<String, double> compactRamp = {
    'display': 28,
    'title': 17,
    'headline': 15,
    'body': 13,
    'caption': 12,
    'micro': 11,
    'data': 13,
    'mono': 12,
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// Spacing (4 pt grid)
// ─────────────────────────────────────────────────────────────────────────────

class AppSpace {
  const AppSpace._();

  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;

  /// Only valid inside an icon + label pair.
  static const double iconGap = 6.0;
  static const double hairline = 0.7;
}

// ─────────────────────────────────────────────────────────────────────────────
// Radii
// ─────────────────────────────────────────────────────────────────────────────

class AppRadius {
  const AppRadius._();

  static const double control = 10.0;
  static const double chip = 10.0;
  static const double card = 16.0;
  static const double sheet = 20.0;
  static const double pill = 999.0;

  static BorderRadius get controlBorder => BorderRadius.circular(control);
  static BorderRadius get chipBorder => BorderRadius.circular(chip);
  static BorderRadius get cardBorder => BorderRadius.circular(card);
  static BorderRadius get sheetBorder => BorderRadius.circular(sheet);
}

// ─────────────────────────────────────────────────────────────────────────────
// Depth & chrome metrics
// ─────────────────────────────────────────────────────────────────────────────

class AppDepth {
  const AppDepth._();

  static const double card = 0.0;
  static const double fab = 6.0;
  static const double sheet = 12.0;
  static const double dialog = 24.0;
}

/// Minimum heights — never fixed heights, so large text reflows.
class AppBarMetrics {
  const AppBarMetrics._();

  static const double appBar = 56.0;
  static const double navBar = 64.0;
  static const double toolStrip = 48.0;
  static const double navBarMaxWidth = 720.0;
}

// ─────────────────────────────────────────────────────────────────────────────
// Motion
// ─────────────────────────────────────────────────────────────────────────────

/// Three durations, two curves. `reduceMotion` short-circuits here so no
/// animation has to remember accessibility on its own.
class AppMotion {
  const AppMotion._();

  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration enter = Duration(milliseconds: 320);

  static const Curve curveIn = Curves.easeOutCubic;
  static const Curve curveState = Curves.easeInOutCubic;

  static Duration respect(bool reduceMotion, Duration duration) =>
      reduceMotion ? Duration.zero : duration;
}

/// Grows a small control's tap area to [AppDensity.minTap] on touch screens
/// without changing how it looks; on desktop it changes nothing.
class TouchTarget extends StatelessWidget {
  final Widget child;
  const TouchTarget({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final t = AppDensity.minTap(context);
    if (t == 0) return child;
    return ConstrainedBox(constraints: BoxConstraints(minWidth: t, minHeight: t), child: Center(widthFactor: 1, heightFactor: 1, child: child));
  }
}
