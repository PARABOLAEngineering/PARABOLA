import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../theme.dart';
import '../utils/astro_symbols.dart';
import 'actual_sky_frame.dart';
import 'vector_planetarium_renderer.dart' show planetariumBodyColor;

const _kSkyTop = Color(0xFF02040B);
const _kSkyMid = Color(0xFF0C1833);
const _kEcliptic = Color(0xFFFFD670);
const _kBoundary = Color(0xFF8AB4FF);
const _kFigure = Color(0xFF9AC0FF);
const _kStar = Color(0xFFE8F1FF);
const _kWhite = Color(0xFFFFFFFF);

double _wrap180(double d) {
  final r = (d + 180.0) % 360.0;
  return (r < 0 ? r + 360.0 : r) - 180.0;
}

double _norm360(double d) {
  final r = d % 360.0;
  return r < 0 ? r + 360.0 : r;
}

/// Where the band is looking: ecliptic longitude across, latitude up.
class _BandView {
  final Size size;
  final double centerLon;
  final double spanDeg;
  final double bandDeg;

  /// Ecliptic latitude at mid-height.
  final double centerLat;

  /// -1 when longitude grows to the left (the sky seen facing south).
  final double dir;

  const _BandView(
    this.size,
    this.centerLon,
    this.spanDeg,
    this.bandDeg,
    this.dir, [
    this.centerLat = 0,
  ]);

  double get _scale => size.width / spanDeg;
  // Circles of latitude shrink away from the ecliptic, so the scale across follows the
  // middle of the view: shapes and distances there are the ones in the sky.
  double get k => math.max(
    _scale * math.cos(centerLat * math.pi / 180),
    size.width / 360,
  );
  // Same scale both ways when zoomed in; fill the height when zoomed out.
  double get ky => math.max(_scale, size.height / (2 * bandDeg));

  /// How far the view can tilt before it runs past the last latitude drawn.
  double get maxLat => math.max(0, bandDeg - size.height / (2 * ky));

  Offset at(double lon, double lat) => Offset(
    size.width / 2 + dir * _wrap180(lon - centerLon) * k,
    size.height / 2 - (lat - centerLat) * ky,
  );

  double lonAtX(double x) =>
      _norm360(centerLon + dir * (x - size.width / 2) / k);

  bool visibleX(double x, [double margin = 0]) =>
      x >= -margin && x <= size.width + margin;
}

/// The ecliptic as a horizontal strip of the real sky: IAU constellation
/// boundaries, figures, stars, and the bodies in the constellations that hold
/// them. Drag or arrow keys pan (wrapping at 360°), pinch, wheel or +/- zoom,
/// Tab steps between bodies and N between the named stars in view.
class ActualSkyBand extends StatefulWidget {
  final ActualSkyFrame frame;

  /// Body to centre on first; the Sun when null.
  final int? focusBodyId;

  /// True draws longitude growing to the left, as the sky looks facing south
  /// from the northern hemisphere.
  final bool lonIncreasesLeft;

  /// Opens the article of a fixed star, by its catalogue id.
  final ValueChanged<String>? onOpenStar;

  const ActualSkyBand({
    super.key,
    required this.frame,
    this.focusBodyId,
    this.lonIncreasesLeft = true,
    this.onOpenStar,
  });

  @override
  State<ActualSkyBand> createState() => _ActualSkyBandState();
}

class _ActualSkyBandState extends State<ActualSkyBand>
    with SingleTickerProviderStateMixin {
  static const _minSpan = 15.0;
  static const _maxSpan = 360.0;

  late double _center;
  double _centerLat = 0;
  double _span = 90.0;

  /// Index into the bodies, then the named stars.
  int? _selected;
  late List<ActualSkyStar> _stars = _named(widget.frame);
  final _focus = FocusNode(debugLabel: 'ActualSkyBand');
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: AppMotion.enter,
  );
  double _glideFrom = 0, _glideBy = 0, _glideFromLat = 0, _glideByLat = 0;
  // Scale-gesture anchor.
  double _anchorLon = 0, _anchorLat = 0, _anchorSpan = 90;
  _StaticLayer? _layer;

  double get _dir => widget.lonIncreasesLeft ? -1.0 : 1.0;
  List<ActualSkyBody> get _bodies => widget.frame.bodies;

  static List<ActualSkyStar> _named(ActualSkyFrame f) =>
      f.stars.where((s) => s.catalogue).toList();

  (double, double) _placeOf(int i) => i < _bodies.length
      ? (_bodies[i].lon, _bodies[i].lat)
      : (_stars[i - _bodies.length].lon, _stars[i - _bodies.length].lat);

  String _spokenOf(int i) => i < _bodies.length
      ? _bodies[i].spokenSummary
      : _spokenStar(widget.frame, _stars[i - _bodies.length]);

  @override
  void initState() {
    super.initState();
    _center = _initialCenter();
    _glide.addListener(
      () => setState(() {
        final t = Curves.easeInOutCubic.transform(_glide.value);
        _center = _norm360(_glideFrom + _glideBy * t);
        _centerLat = _glideFromLat + _glideByLat * t;
      }),
    );
  }

  double _initialCenter() {
    final want = widget.focusBodyId ?? 0;
    final b =
        _bodies.where((b) => b.id == want).firstOrNull ?? _bodies.firstOrNull;
    return b?.lon ?? 0.0;
  }

  @override
  void didUpdateWidget(ActualSkyBand old) {
    super.didUpdateWidget(old);
    if (old.frame != widget.frame) {
      _layer = null;
      final named = _named(widget.frame);
      if (old.frame.bodies.length != _bodies.length || named.length != _stars.length) {
        _selected = null;
      }
      _stars = named;
    }
    if (old.focusBodyId != widget.focusBodyId) _center = _initialCenter();
  }

  @override
  void dispose() {
    _glide.dispose();
    _focus.dispose();
    _layer?.picture.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      AppThemeController.instance.reduceMotionActive;

  void _glideTo(double lon, double lat) {
    _glide.stop();
    final by = _wrap180(lon - _center);
    // Stay level with the ecliptic unless that would leave the target out of sight.
    final view = _view(context.size ?? const Size(360, 220));
    final level = view.size.height / 2 / view.ky - 4;
    final toLat = lat.abs() < level ? 0.0 : lat.clamp(-view.maxLat, view.maxLat).toDouble();
    if (_reduceMotion) {
      setState(() {
        _center = _norm360(lon);
        _centerLat = toLat;
      });
      return;
    }
    _glideFrom = _center;
    _glideBy = by;
    _glideFromLat = _centerLat;
    _glideByLat = toLat - _centerLat;
    _glide.forward(from: 0);
  }

  void _select(int? i, {bool centre = false}) {
    setState(() => _selected = i);
    if (i == null) return;
    if (centre) _glideTo(_placeOf(i).$1, _placeOf(i).$2);
    SemanticsService.sendAnnouncement(
      View.of(context),
      _spokenOf(i),
      Directionality.of(context),
    );
  }

  void _pan(Size size, double steps) {
    _glide.stop();
    setState(() => _center = _norm360(_center + _dir * steps * _span / 8));
  }

  void _tilt(Size size, double steps) {
    _glide.stop();
    final max = _view(size).maxLat;
    setState(() => _centerLat = (_centerLat + steps * _span / 8).clamp(-max, max));
  }

  /// The next named star in view, left to right.
  void _nextStar(Size size, bool back) {
    final view = _view(size);
    final seen = [
      for (var i = 0; i < _stars.length; i++)
        if ((Offset.zero & size).contains(view.at(_stars[i].lon, _stars[i].lat)))
          (_bodies.length + i, view.at(_stars[i].lon, _stars[i].lat).dx),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    if (seen.isEmpty) return;
    final at = seen.indexWhere((s) => s.$1 == _selected);
    final next = at < 0 ? (back ? seen.length - 1 : 0) : at + (back ? -1 : 1);
    _select(seen[next % seen.length].$1);
  }

  void _zoom(double factor, Size size, [double? focalX]) {
    final view = _view(size);
    final fx = focalX ?? size.width / 2;
    final lon = view.lonAtX(fx);
    final span = (_span * factor).clamp(_minSpan, _maxSpan);
    setState(() {
      _span = span;
      final zoomed = _view(size);
      _centerLat = _centerLat.clamp(-zoomed.maxLat, zoomed.maxLat).toDouble();
      _center = _norm360(
        lon - _dir * (fx - size.width / 2) / _view(size).k,
      );
    });
  }

  _BandView _view(Size size) =>
      _BandView(size, _center, _span, widget.frame.bandDeg, _dir, _centerLat);

  KeyEventResult _onKey(FocusNode node, KeyEvent e, Size size) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _pan(size, -1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _pan(size, 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _tilt(size, 1);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _tilt(size, -1);
    } else if (key == LogicalKeyboardKey.keyN) {
      _nextStar(size, HardwareKeyboard.instance.isShiftPressed);
    } else if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _zoom(1 / 1.4, size);
    } else if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _zoom(1.4, size);
    } else if (key == LogicalKeyboardKey.escape && _selected != null) {
      _select(null);
    } else if (key == LogicalKeyboardKey.tab && _bodies.isNotEmpty) {
      final back = HardwareKeyboard.instance.isShiftPressed;
      final sel = _selected;
      final next = sel == null || sel >= _bodies.length
          ? (back ? _bodies.length - 1 : 0)
          : sel + (back ? -1 : 1);
      // Past the last body Tab leaves the band, so focus is never trapped.
      if (next < 0 || next >= _bodies.length) {
        _select(null);
        return KeyEventResult.ignored;
      }
      _select(next, centre: true);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// A body under the finger first, then a named star.
  int? _hit(Offset p, _BandView view) {
    int? best;
    var bestD = 24.0;
    for (var i = 0; i < _bodies.length; i++) {
      final d = (view.at(_bodies[i].lon, _bodies[i].lat) - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best != null) return best;
    for (var i = 0; i < _stars.length; i++) {
      final d = (view.at(_stars[i].lon, _stars[i].lat) - p).distance;
      if (d < bestD) {
        bestD = d;
        best = _bodies.length + i;
      }
    }
    return best;
  }

  _StaticLayer _staticLayer(_BandView view) {
    final l = _layer;
    if (l != null && l.matches(widget.frame, view)) return l;
    l?.picture.dispose();
    return _layer = _StaticLayer.record(widget.frame, view);
  }

  String _summary(_BandView view) {
    final from = view.lonAtX(widget.lonIncreasesLeft ? view.size.width : 0);
    final to = view.lonAtX(widget.lonIncreasesLeft ? 0 : view.size.width);
    final l = appL10n();
    final held = _bodies
        .map((b) => l.skyBodyIn(localizeAstroName(l, b.name), b.constellation.name))
        .join('; ');
    return l.skyBandSummary('${from.round()}', '${to.round()}', held);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.hasBoundedHeight ? c.maxHeight : 220);
        final view = _view(size);
        final layer = _staticLayer(view);
        final sel = _selected;
        return Focus(
          focusNode: _focus,
          onKeyEvent: (n, e) => _onKey(n, e, size),
          child: Semantics(
            container: true,
            label: _summary(view),
            hint: appL10n().skyBandHint,
            onIncrease: () => _pan(size, 1),
            onDecrease: () => _pan(size, -1),
            child: Listener(
              onPointerSignal: (s) {
                if (s is PointerScrollEvent) {
                  _zoom(
                    math.exp(s.scrollDelta.dy / 400),
                    size,
                    s.localPosition.dx,
                  );
                }
              },
              child: GestureDetector(
                onTapDown: (_) => _focus.requestFocus(),
                onTapUp: (d) => _select(_hit(d.localPosition, view)),
                onScaleStart: (d) {
                  _glide.stop();
                  _anchorLon = view.lonAtX(d.localFocalPoint.dx);
                  _anchorLat =
                      _centerLat -
                      (d.localFocalPoint.dy - size.height / 2) / view.ky;
                  _anchorSpan = _span;
                },
                onScaleUpdate: (d) => setState(() {
                  _span = (_anchorSpan / d.scale).clamp(_minSpan, _maxSpan);
                  final moved = _view(size);
                  _centerLat =
                      (_anchorLat +
                              (d.localFocalPoint.dy - size.height / 2) /
                                  moved.ky)
                          .clamp(-moved.maxLat, moved.maxLat)
                          .toDouble();
                  _center = _norm360(
                    _anchorLon -
                        _dir *
                            (d.localFocalPoint.dx - size.width / 2) /
                            _view(size).k,
                  );
                }),
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    CustomPaint(
                      size: size,
                      painter: _BandPainter(
                        frame: widget.frame,
                        view: view,
                        layer: layer,
                        stars: _stars,
                        selected: sel,
                        onSelect: (i) => _select(i, centre: true),
                      ),
                    ),
                    // A finger moving up or down scrolls the page, so tilting has buttons too.
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _tiltButton('▲', appL10n().skyLookNorth, 2, size, view),
                          _tiltButton('▼', appL10n().skyLookSouth, -2, size, view),
                        ],
                      ),
                    ),
                    if (sel != null)
                      _tooltip(
                        sel,
                        view.at(_placeOf(sel).$1, _placeOf(sel).$2),
                        size,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tiltButton(
    String mark,
    String label,
    double steps,
    Size size,
    _BandView view,
  ) {
    final can = _centerLat * steps.sign < view.maxLat - 0.01;
    return Semantics(
      button: true,
      enabled: can,
      label: label,
      excludeSemantics: true,
      onTap: can ? () => _tilt(size, steps) : null,
      child: GestureDetector(
        key: Key(steps > 0 ? 'sky_look_north' : 'sky_look_south'),
        behavior: HitTestBehavior.opaque,
        onTap: can ? () => _tilt(size, steps) : null,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Text(
              mark,
              style: TextStyle(
                color: _kWhite.withValues(alpha: can ? 0.8 : 0.25),
                fontSize: 14,
                fontFamily: 'AstroSymbols',
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tooltip(int index, Offset at, Size size) {
    const w = 236.0;
    final left = (at.dx - w / 2)
        .clamp(4.0, math.max(4.0, size.width - w - 4))
        .toDouble();
    final below = at.dy < size.height / 2;
    final small = TextStyle(
      color: _kWhite.withValues(alpha: 0.78),
      fontSize: 12,
    );
    final l = appL10n();
    String raDec(double ra, double dec) =>
        l.skyRaDec(_hms(ra), '${formatDecimal(dec, 2)}°');
    final String title;
    final List<String> lines;
    VoidCallback? open;
    String? openLabel;
    if (index < _bodies.length) {
      final b = _bodies[index];
      final n = b.nearestNeighbour;
      final deg = formatDecimal(b.boundaryDistDeg, 1);
      title = l.skyBodyIn(localizeAstroName(l, b.name), b.constellation.name);
      lines = [
        raDec(b.ra, b.dec),
        if (n != null)
          b.nearBoundary
              ? l.skyNearBoundary(n.name, deg)
              : l.skyFromBoundary(deg, n.name),
        l.skyEclipticLatitude(formatDecimal(b.lat.abs(), 1)),
      ];
    } else {
      final s = _stars[index - _bodies.length];
      title = l.skyBodyIn(s.name, _constellationName(widget.frame, s.con));
      lines = [raDec(s.ra, s.dec), l.skyStarMag(formatDecimal(s.mag, 1))];
      if (widget.onOpenStar != null) {
        open = () => widget.onOpenStar!(s.key);
        openLabel = l.skyOpenStar(s.name);
      }
    }
    return Positioned(
      left: left,
      top: below ? at.dy + 18 : null,
      bottom: below ? null : size.height - at.dy + 18,
      width: w,
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xEE0C1528),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBoundary.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _kWhite,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              for (final t in lines) Text(t, style: small),
              if (open != null)
                Semantics(
                  button: true,
                  child: GestureDetector(
                    key: const Key('sky_open_star'),
                    behavior: HitTestBehavior.opaque,
                    onTap: open,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        openLabel!,
                        style: const TextStyle(
                          color: _kEcliptic,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _hms(double raDeg) {
    final totalMin = (_norm360(raDeg) / 15.0 * 60).round();
    return '${totalMin ~/ 60}h ${(totalMin % 60).toString().padLeft(2, '0')}m';
  }
}

String _constellationName(ActualSkyFrame f, String abbr) =>
    f.labels.where((l) => l.abbr == abbr).firstOrNull?.name ?? abbr;

String _spokenStar(ActualSkyFrame f, ActualSkyStar s) => appL10n().skyStarSpoken(
  s.name,
  _constellationName(f, s.con),
  formatDecimal(s.mag, 1),
);

/// Stars, boundaries, figures, labels and the longitude scale, recorded once
/// per frame and scale; panning only translates it.
class _StaticLayer {
  final ActualSkyFrame frame;
  final double k, ky, height, dir;
  final ui.Picture picture;

  _StaticLayer(
    this.frame,
    this.k,
    this.ky,
    this.height,
    this.dir,
    this.picture,
  );

  bool matches(ActualSkyFrame f, _BandView v) =>
      identical(f, frame) &&
      v.k == k &&
      v.ky == ky &&
      v.size.height == height &&
      v.dir == dir;

  /// Picture x = dir·lon·k; the painter translates and repeats it each 360°.
  static _StaticLayer record(ActualSkyFrame frame, _BandView v) {
    final k = v.k, ky = v.ky, h = v.size.height, dir = v.dir;
    Offset p(double lon, double lat) => Offset(dir * lon * k, h / 2 - lat * ky);
    final held = {for (final b in frame.bodies) b.constellation.abbr};
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);

    // Longitude scale along the ecliptic.
    final step = k * 10 >= 40 ? 10 : 30;
    final tick = Paint()
      ..color = _kEcliptic.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var lon = 0; lon < 360; lon += step) {
      final o = p(lon.toDouble(), 0);
      canvas.drawLine(o.translate(0, -4), o.translate(0, 4), tick);
      _text(
        canvas,
        '$lon°',
        o.translate(0, 12),
        color: _kEcliptic.withValues(alpha: 0.45),
        size: 9,
      );
    }

    for (final b in frame.boundaries) {
      if (b.points.length < 2) continue;
      final hot = held.contains(b.a) || held.contains(b.b);
      final path = Path()
        ..moveTo(
          p(b.points[0][0], b.points[0][1]).dx,
          p(b.points[0][0], b.points[0][1]).dy,
        );
      for (final q in b.points.skip(1)) {
        final o = p(q[0], q[1]);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hot ? 1.2 : 0.8
          ..color = _kBoundary.withValues(alpha: hot ? 0.5 : 0.2),
      );
    }

    for (final f in frame.figures) {
      final paint = Paint()
        ..strokeWidth = 1
        ..color = _kFigure.withValues(
          alpha: held.contains(f.abbr) ? 0.55 : 0.28,
        );
      for (final s in f.segments) {
        // Keep a segment that straddles 0°/360° on one side.
        final lon2 = s[0] + _wrap180(s[2] - s[0]);
        canvas.drawLine(p(s[0], s[1]), p(lon2, s[3]), paint);
      }
    }

    for (final s in frame.stars) {
      final r = (3.4 - 0.55 * s.mag).clamp(0.6, 3.6);
      final o = p(s.lon, s.lat);
      if (s.mag < 2.0) {
        canvas.drawCircle(
          o,
          r * 2.4,
          Paint()..color = _kStar.withValues(alpha: 0.08),
        );
      }
      canvas.drawCircle(o, r, Paint()..color = _kStar.withValues(alpha: 0.92));
    }

    final taken = <Rect>[];
    for (final l in frame.labels) {
      final hot = held.contains(l.abbr);
      taken.add(_text(
        canvas,
        l.name.toUpperCase(),
        p(l.lon, l.lat),
        color: (hot ? const Color(0xFFFFE5B4) : _kBoundary).withValues(
          alpha: hot ? 0.95 : 0.55,
        ),
        size: hot ? 11 : 10,
        bold: hot,
        spacing: 1.6,
      ));
    }

    // Names of the fixed stars, brightest first; one that would cover another waits for a zoom.
    final named = frame.stars.where((s) => s.catalogue).toList()
      ..sort((a, b) => a.mag.compareTo(b.mag));
    for (final s in named) {
      final tp = _layout(s.name, color: _kStar.withValues(alpha: 0.85), size: 10.5);
      final at = p(s.lon, s.lat) + Offset(6, -tp.height / 2);
      final box = (at & tp.size).inflate(2);
      if (taken.any(box.overlaps)) continue;
      taken.add(box);
      tp.paint(canvas, at);
    }

    return _StaticLayer(frame, k, ky, h, dir, rec.endRecording());
  }
}

TextPainter _layout(
  String s, {
  required Color color,
  double size = 10,
  bool bold = false,
  double spacing = 0,
  String? family,
}) => TextPainter(
  text: TextSpan(
    text: s,
    style: TextStyle(
      color: color,
      fontSize: size,
      fontFamily: family,
      letterSpacing: spacing,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

/// Draws [s] centred on [c] and returns the box it fills.
Rect _text(
  Canvas canvas,
  String s,
  Offset c, {
  required Color color,
  double size = 10,
  bool bold = false,
  double spacing = 0,
  String? family,
}) {
  final tp = _layout(
    s,
    color: color,
    size: size,
    bold: bold,
    spacing: spacing,
    family: family,
  );
  final at = c - Offset(tp.width / 2, tp.height / 2);
  tp.paint(canvas, at);
  return at & tp.size;
}

class _BandPainter extends CustomPainter {
  final ActualSkyFrame frame;
  final _BandView view;
  final _StaticLayer layer;
  final List<ActualSkyStar> stars;
  final int? selected;
  final ValueChanged<int> onSelect;

  _BandPainter({
    required this.frame,
    required this.view,
    required this.layer,
    required this.stars,
    required this.selected,
    required this.onSelect,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_kSkyTop, _kSkyMid, _kSkyTop],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRect(rect);
    // Glow of the zodiacal band, then the ecliptic itself.
    final band = view.ky * 8;
    final ecliptic = view.at(view.centerLon, 0).dy;
    canvas.drawRect(
      Rect.fromLTWH(0, ecliptic - band, size.width, band * 2),
      Paint()..color = _kEcliptic.withValues(alpha: 0.035),
    );
    canvas.drawLine(
      Offset(0, ecliptic),
      Offset(size.width, ecliptic),
      Paint()
        ..color = _kEcliptic.withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );

    final full = 360 * view.k;
    final tx = size.width / 2 - view.dir * view.centerLon * view.k;
    for (var n = -2; n <= 2; n++) {
      final x = tx + n * full;
      // The picture spans [0, dir·full]; skip copies that miss the screen.
      final lo = math.min(x, x + view.dir * full),
          hi = math.max(x, x + view.dir * full);
      if (hi < -200 || lo > size.width + 200) continue;
      canvas.save();
      canvas.translate(x, view.centerLat * view.ky);
      canvas.drawPicture(layer.picture);
      canvas.restore();
    }

    final sel = selected;
    if (sel != null && sel >= frame.bodies.length) {
      final s = stars[sel - frame.bodies.length];
      canvas.drawCircle(
        view.at(s.lon, s.lat),
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = _kWhite.withValues(alpha: 0.9),
      );
    }

    for (var i = 0; i < frame.bodies.length; i++) {
      final b = frame.bodies[i];
      final o = view.at(b.lon, b.lat);
      if (!view.visibleX(o.dx, 40)) continue;
      final col = planetariumBodyColor(b.name);
      final r = b.name == 'Sun'
          ? 7.0
          : b.name == 'Moon'
          ? 6.0
          : 4.5;
      canvas.drawCircle(
        o,
        r * 2.6,
        Paint()..color = col.withValues(alpha: 0.14),
      );
      canvas.drawCircle(o, r, Paint()..color = col);
      if (i == selected) {
        canvas.drawCircle(
          o,
          r + 6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = _kWhite.withValues(alpha: 0.9),
        );
      }
      _text(
        canvas,
        bodyGlyph(b.name),
        o.translate(0, -r - 11),
        color: col,
        size: 14,
        bold: true,
        family: 'AstroSymbols',
      );
      if (b.nearBoundary) {
        // Dotted ring: the boundary is within ΔT and parallax uncertainty.
        canvas.drawCircle(
          o,
          r + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = col.withValues(alpha: 0.6),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.frame != frame ||
      old.layer != layer ||
      old.selected != selected ||
      old.view.centerLon != view.centerLon ||
      old.view.centerLat != view.centerLat ||
      old.view.spanDeg != view.spanDeg;

  @override
  bool shouldRebuildSemantics(_BandPainter old) => shouldRepaint(old);

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    final l10n = appL10n();
    final nodes = <CustomPainterSemantics>[];
    for (var i = 0; i < frame.bodies.length; i++) {
      final b = frame.bodies[i];
      final o = view.at(b.lon, b.lat);
      final label = o.dx < 0
          ? l10n.skyOffLeft(b.spokenSummary)
          : o.dx > size.width
          ? l10n.skyOffRight(b.spokenSummary)
          : b.spokenSummary;
      final x = o.dx.clamp(12.0, size.width - 12.0);
      final y = o.dy.clamp(12.0, size.height - 12.0);
      nodes.add(
        CustomPainterSemantics(
          key: ValueKey('sky-body-${b.id}'),
          rect: Rect.fromCenter(center: Offset(x, y), width: 24, height: 24),
          properties: SemanticsProperties(
            label: label,
            selected: i == selected,
            button: true,
            onTap: () => onSelect(i),
            textDirection: TextDirection.ltr,
          ),
        ),
      );
    }
    for (var i = 0; i < stars.length; i++) {
      final o = view.at(stars[i].lon, stars[i].lat);
      if (!(Offset.zero & size).contains(o)) continue;
      nodes.add(
        CustomPainterSemantics(
          key: ValueKey('sky-star-${stars[i].key}'),
          rect: Rect.fromCenter(center: o, width: 24, height: 24),
          properties: SemanticsProperties(
            label: _spokenStar(frame, stars[i]),
            selected: frame.bodies.length + i == selected,
            button: true,
            onTap: () => onSelect(frame.bodies.length + i),
            textDirection: TextDirection.ltr,
          ),
        ),
      );
    }
    final held = <String, List<String>>{};
    for (final b in frame.bodies) {
      (held[b.constellation.abbr] ??= []).add(localizeAstroName(l10n, b.name));
    }
    for (final l in frame.labels) {
      final o = view.at(l.lon, l.lat);
      if (!view.visibleX(o.dx) || o.dy < 0 || o.dy > size.height) continue;
      final names = held[l.abbr];
      nodes.add(
        CustomPainterSemantics(
          key: ValueKey('sky-con-${l.abbr}-${l.lon}'),
          rect: Rect.fromCenter(center: o, width: 80, height: 18),
          properties: SemanticsProperties(
            label: names == null
                ? l10n.skyConstellation(l.name)
                : l10n.skyConstellationHolds(l.name, names.join(l10n.skyAnd)),
            textDirection: TextDirection.ltr,
          ),
        ),
      );
    }
    return nodes;
  };
}
